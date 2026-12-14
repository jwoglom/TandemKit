import CoreBluetooth
import LoopKit
@testable import TandemKit
import XCTest

/// Handing the pump to another controller (a watch) and taking it back. A Mobi keeps one pairing key and
/// one link, so the other controller takes it by pairing, and so does this one to take it back.
@available(macOS 13.0, iOS 14.0, *) final class DeviceHandoffTests: XCTestCase {
    private static let pumpSerial: UInt32 = 246_810
    private static let referenceDay = Calendar.current.startOfDay(for: Date(timeIntervalSinceReferenceDate: 700_000_000))
    private static let key = Data(repeating: 0x5A, count: 32)

    private var bluetooth: StubPumpBluetooth!
    private var clock: ManualClock!
    private var manager: TandemPumpManager!
    private var delegate: MockPumpManagerDelegate!
    private var delegateQueue: DispatchQueue!
    private var runningPercent: Int?

    override func setUp() {
        super.setUp()
        bluetooth = StubPumpBluetooth()
        clock = ManualClock(Self.referenceDay.addingTimeInterval(.hours(10)))
    }

    override func tearDown() {
        manager = nil
        delegate = nil
        delegateQueue = nil
        clock = nil
        bluetooth = nil
        super.tearDown()
    }

    private func pairedState() -> TandemPumpManagerState {
        let schedule = BasalRateSchedule(dailyItems: [RepeatingScheduleValue(startTime: 0, value: 1.0)])!
        var state = TandemPumpManagerState(basalRateSchedule: schedule, maxBasalRateUnitsPerHour: 3, maxBolusUnits: 8)
        state.onboarded = true
        state.hasSyncedBasalRateSchedule = true
        state.insulinType = .novolog
        state.pumpState.derivedSecret = Self.key
        state.pumpState.serverNonce = Data(repeating: 1, count: 8)
        state.pumpState.pincode = "123456"
        state.pumpState.peripheralUuid = "0E6D5E5C-7C5A-4B66-9C3B-3F0C9B5D3A11"
        state.pumpState.pumpSerial = Self.pumpSerial
        state.lastPumpSerial = Self.pumpSerial
        state.isConnected = true
        state.basalDose = UnfinalizedDose(basalRate: 1.0, insulinType: .novolog, startDate: clock.now)
        return state
    }

    private func start(_ state: TandemPumpManagerState) {
        manager = TandemPumpManager(state: state, bluetooth: bluetooth, clock: clock)
        delegate = MockPumpManagerDelegate()
        delegate.journalClock = clock
        delegateQueue = DispatchQueue(label: "device-handoff-test")
        manager.pumpManagerDelegate = delegate
        manager.delegateQueue = delegateQueue
        delegateQueue.sync {}

        bluetooth.stub(CurrentBasalStatusRequest.self) { [unowned self] _ in
            CurrentBasalStatusResponse(
                profileBasalRate: 1000,
                currentBasalRate: 1000 * UInt32(self.runningPercent ?? 100) / 100,
                basalModifiedBitmask: self.runningPercent == nil ? 0 : 0x02
            )
        }
        bluetooth.stub(SetTempRateRequest.self) { [unowned self] request in
            self.runningPercent = (request as? SetTempRateRequest)?.percent
            return SetTempRateResponse(status: 0, tempRateId: 41)
        }
        bluetooth.stub(TempRateRequest.self) { [unowned self] _ in
            TempRateResponse(active: self.runningPercent != nil, percentage: self.runningPercent ?? 0, startTimeRaw: 0, duration: 0)
        }
    }

    private var events: [NewPumpEvent] {
        delegateQueue.sync {}
        return delegate.pumpEventBatches.flatMap(\.events)
    }

    private func enactBolusError() -> Error? {
        let done = expectation(description: "enactBolus")
        var reported: Error?
        manager.enactBolus(decisionId: nil, units: 1, activationType: .manualNoRecommendation) { error in
            reported = error
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return reported
    }

    // MARK: - Release

    func testAReleasedPumpKeepsItsKeyAndStaysSetUp() {
        start(pairedState())

        manager.releaseControl()

        XCTAssertTrue(manager.isControlReleased)
        XCTAssertFalse(manager.isControlReady)
        XCTAssertEqual(manager.state.pumpState.derivedSecret, Self.key)
        XCTAssertTrue(manager.isOnboarded)
        XCTAssertEqual(bluetooth.disconnectCount, 1)
        XCTAssertEqual(TandemPumpManagerState(rawValue: manager.rawState).controlHandoff, manager.state.controlHandoff)
    }

    func testAReleasedPumpIsSentNothing() {
        start(pairedState())
        manager.releaseControl()
        bluetooth.resetRecordedTraffic()

        let error = enactBolusError()

        guard case let PumpManagerError.communication(underlying)? = error as? PumpManagerError,
              case PumpCommError.controlReleased? = underlying as? PumpCommError
        else {
            return XCTFail("expected controlReleased, got \(String(describing: error))")
        }
        XCTAssertTrue(bluetooth.sent(BolusPermissionRequest.self).isEmpty)
        XCTAssertFalse(manager.mayReconnect)
    }

    func testAReleaseFinalizesTheRunningTempBasalAndReportsNoPumpRemoved() {
        start(pairedState())
        let enacted = expectation(description: "temp basal")
        manager.enactTempBasal(decisionId: nil, unitsPerHour: 0.5, for: .minutes(30)) { error in
            XCTAssertNil(error)
            enacted.fulfill()
        }
        wait(for: [enacted], timeout: 5)
        clock.advance(by: .minutes(10))

        manager.releaseControl()

        delegateQueue.sync {}
        let batch = delegate.pumpEventBatches.last
        let temps = (batch?.events ?? []).compactMap(\.dose).filter { $0.type == .tempBasal }
        XCTAssertEqual(batch?.replacePendingEvents, true)
        XCTAssertEqual(temps.map(\.isMutable), [false, false], "cut at the release, and what the pump runs on of it")
        XCTAssertEqual(temps.first?.endDate, clock.now)
        XCTAssertEqual(temps.last?.startDate, clock.now)
        XCTAssertNotEqual(manager.state.basalDose.type, .tempBasal)
        XCTAssertFalse(events.contains { $0.type == .replaceComponent(componentType: .pump) })
    }

    private func runningBolus(unconfirmed: Bool = false) -> UnfinalizedDose {
        var dose = UnfinalizedDose(
            units: 2,
            duration: TandemPumpCapabilities.estimatedBolusDuration(toDeliver: 2),
            activationType: .manualNoRecommendation,
            insulinType: .novolog,
            bolusId: 77
        )
        dose.isUnconfirmed = unconfirmed
        return dose
    }

    func testAReleaseIsRefusedWhileABolusThisControllerStartedRuns() {
        var state = pairedState()
        state.bolusDose = runningBolus()
        start(state)

        manager.releaseControl()

        XCTAssertEqual(manager.releaseRefusal, .bolusIsRunning)
        XCTAssertFalse(manager.isControlReleased)
        XCTAssertEqual(bluetooth.disconnectCount, 0)
        XCTAssertTrue(events.isEmpty, "nothing the host holds is finalized by a release that did not happen")
    }

    func testAReleaseIsRefusedWhileDeliveryIsUncertain() {
        var state = pairedState()
        state.bolusDose = runningBolus(unconfirmed: true)
        start(state)

        manager.releaseControl()

        XCTAssertEqual(manager.releaseRefusal, .deliveryIsUncertain)
        XCTAssertFalse(manager.isControlReleased)
    }

    // MARK: - Export and adoption

    func testAnExportCarriesNoKeyAndNothingOfThisControllersRecords() {
        var state = pairedState()
        state.lastReconciliation = clock.now
        state.latestInsulinOnBoard = 2.5
        state.bolusReportLedger = BolusReportLedger(trackingSince: clock.now.addingTimeInterval(-.hours(30)))
        start(state)

        let export = manager.exportConfiguration()
        let shared = TandemPumpManagerState(rawValue: export.state)

        XCTAssertEqual(export.managerIdentifier, TandemPumpManager.pluginIdentifier)
        XCTAssertEqual(export.asOf, clock.now)
        XCTAssertNil(shared.pumpState.derivedSecret)
        XCTAssertNil(shared.pumpState.serverNonce)
        XCTAssertNil(shared.pumpState.pincode)
        XCTAssertNil(shared.pumpState.peripheralUuid)
        XCTAssertNil(shared.lastReconciliation)
        XCTAssertNil(shared.latestInsulinOnBoard)
        XCTAssertEqual(shared.lastPumpSerial, Self.pumpSerial)
        XCTAssertEqual(shared.settings, manager.state.settings)
        XCTAssertEqual(shared.basalRateSchedule.items.map(\.value), [1.0])
        XCTAssertTrue(shared.hasSyncedBasalRateSchedule)
        XCTAssertEqual(shared.insulinType, .novolog)
        XCTAssertEqual(manager.localState?[TandemPumpManagerState.localPeripheralKey] as? String, state.pumpState.peripheralUuid)
    }

    func testAnAdoptedManagerIsSetUpButHoldsNothingUntilItPairs() throws {
        start(pairedState())
        let export = manager.exportConfiguration()
        let watchBluetooth = StubPumpBluetooth()

        let adopted = try XCTUnwrap(TandemPumpManagerState(adopting: export, localState: ["peripheralUuid": "WATCH-HANDLE"]))
        let watch = TandemPumpManager(state: adopted, bluetooth: watchBluetooth, clock: clock)

        XCTAssertTrue(watch.isOnboarded)
        XCTAssertFalse(watch.isPaired)
        XCTAssertFalse(watch.isControlReleased)
        XCTAssertFalse(watch.isControlReady)
        XCTAssertTrue(watch.state.controlHandoff.needsPairing)
        XCTAssertTrue(watch.state.adoptedFromAnotherController)
        XCTAssertEqual(watch.state.historyBeforePairing, .held)
        XCTAssertEqual(watch.state.pumpState.peripheralUuid, "WATCH-HANDLE")
        guard case PumpCommError.controlNeedsPairing? = watch.controlRefusal else {
            return XCTFail("expected controlNeedsPairing, got \(String(describing: watch.controlRefusal))")
        }
        XCTAssertTrue(TandemPumpManager.takeControlNeedsSearch(adopting: export, localState: nil))
    }

    func testAnotherPluginsExportIsNotAdopted() {
        let export = SharedDeviceConfiguration(managerIdentifier: "Omni", asOf: clock.now, state: [:])

        XCTAssertNil(TandemPumpManagerState(adopting: export, localState: nil))
    }

    // MARK: - Taking back with the key held

    func testAKeyThePumpStillTakesEndsTheReleaseWithoutPairing() {
        start(pairedState())
        manager.releaseControl()

        manager.takeControl()
        XCTAssertTrue(manager.state.controlHandoff.isTaking)
        XCTAssertNil(manager.controlRefusal)
        manager.didReconnect()

        XCTAssertTrue(manager.state.controlHandoff.isHolding)
        delegateQueue.sync {}
        XCTAssertEqual(delegate.controlBecameReadyCount, 1)
    }

    func testAKeyThePumpEndsEveryHandshakeWithNeedsPairing() {
        start(pairedState())
        manager.releaseControl()
        manager.takeControl()

        manager.handshakeKeepsFailing()

        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
        XCTAssertTrue(manager.isOnboarded)
        XCTAssertFalse(manager.mayReconnect)
        delegateQueue.sync {}
        XCTAssertEqual(delegate.controlBecameReadyCount, 0)
    }

    func testAReleaseWithNoKeyNeedsPairingToTake() {
        var state = pairedState()
        state.pumpState.derivedSecret = nil
        state.controlHandoff = .released(at: clock.now)
        start(state)

        manager.takeControl()

        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
    }

    // MARK: - The pairing replaced

    func testALentPumpThatEndsEveryHandshakeWasPairedAgainByItsLender() {
        var state = pairedState()
        state.adoptedFromAnotherController = true
        start(state)

        manager.handshakeKeepsFailing()

        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
        XCTAssertFalse(manager.state.isConnected)
    }

    func testALentPumpWhoseKeyStopsWorkingRefusesSessionsUntilTheRefusalIsLifted() {
        var state = pairedState()
        state.adoptedFromAnotherController = true
        start(state)

        manager.handshakeKeepsFailing()

        XCTAssertTrue(manager.refusesSessions)
        XCTAssertEqual(manager.foreignSessionDetectedAt, clock.now)
        XCTAssertEqual(TandemPumpManagerState(rawValue: manager.rawState).foreignSessionDetectedAt, clock.now)

        manager.takeControlLiftingRefusal()

        XCTAssertFalse(manager.refusesSessions)
        XCTAssertNil(manager.foreignSessionDetectedAt)
        XCTAssertTrue(manager.state.controlHandoff.needsPairing, "what is left is to pair the pump again")
    }

    func testATakeAfterThisControllersOwnReleaseExpectsTheBorrowersPairing() {
        start(pairedState())
        manager.releaseControl()
        manager.takeControl(supersedingAnotherControllerUntil: clock.now.addingTimeInterval(.minutes(30)))
        XCTAssertTrue(manager.state.controlHandoff.isTaking)

        manager.handshakeKeepsFailing()

        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
        XCTAssertFalse(manager.refusesSessions)
        XCTAssertNil(manager.foreignSessionDetectedAt)
    }

    func testHandshakeFailuresOnAPumpNeverHandedOffStayAConnectionIssue() {
        start(pairedState())

        manager.handshakeKeepsFailing()

        XCTAssertTrue(manager.state.controlHandoff.isHolding)
    }

    // MARK: - Connecting on demand

    func testOnDemandTheDriverNeitherReconnectsNorSyncsOnItsOwn() {
        start(pairedState())
        manager.setConnectsOnDemand(true)
        bluetooth.resetRecordedTraffic()

        manager.didReconnect()

        XCTAssertFalse(manager.mayReconnect)
        XCTAssertTrue(bluetooth.sent(CurrentBasalStatusRequest.self).isEmpty)
    }

    func testAStatusNoOlderThanAskedIsNotReadAgain() {
        var state = pairedState()
        state.lastReconciliation = clock.now.addingTimeInterval(-.minutes(2))
        start(state)
        bluetooth.resetRecordedTraffic()

        let answered = expectation(description: "readStatusIfOlder")
        manager.readStatusIfOlder(than: .minutes(3)) { lastSync in
            XCTAssertEqual(lastSync, state.lastReconciliation)
            answered.fulfill()
        }
        wait(for: [answered], timeout: 5)

        XCTAssertTrue(bluetooth.sent(CurrentBasalStatusRequest.self).isEmpty)
    }

    func testAnOlderStatusIsReadFromThePump() {
        var state = pairedState()
        state.lastReconciliation = clock.now.addingTimeInterval(-.minutes(4))
        start(state)
        bluetooth.resetRecordedTraffic()

        let answered = expectation(description: "readStatusIfOlder")
        manager.readStatusIfOlder(than: .minutes(3)) { _ in answered.fulfill() }
        wait(for: [answered], timeout: 10)

        XCTAssertFalse(bluetooth.sent(CurrentBasalStatusRequest.self).isEmpty)
    }

    func testAReleasedPumpsStatusIsNotRead() {
        start(pairedState())
        manager.releaseControl()
        clock.advance(by: .minutes(10))
        bluetooth.resetRecordedTraffic()

        let answered = expectation(description: "readStatusIfOlder")
        manager.readStatusIfOlder(than: .minutes(3)) { _ in answered.fulfill() }
        wait(for: [answered], timeout: 5)

        XCTAssertTrue(bluetooth.sent(CurrentBasalStatusRequest.self).isEmpty)
    }

    func testReleasingTheLinkDropsIt() {
        start(pairedState())

        manager.releaseLink()

        XCTAssertEqual(bluetooth.releaseLinkCount, 1)
    }

    // MARK: - Taking by pairing

    // CBPeripheral cannot be constructed on Apple platforms, and the virtual pump's needs a central.
    #if os(Linux) && !TANDEMKIT_VIRTUAL_PUMP

    private func takeByPairing(serial: UInt32) -> Error? {
        bluetooth.stub(PumpVersionBRequest.self, with: PumpVersionBResponse(
            softwareName: "",
            configurationBitsA: 0,
            configurationBitsB: 0,
            serialNumber: serial,
            modelNumber: 0,
            pumpRevision: "",
            pcbPartNumberA: 0,
            pcbSerialNumberA: 0,
            pcbRevisionNumberA: ""
        ))
        let done = expectation(description: "pairToTakeControl")
        var reported: Error?
        manager.pairToTakeControl(code: "654321", peripheral: CBPeripheral(identifier: UUID())) { error in
            reported = error
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
        return reported
    }

    func testPairingTheHandedOffPumpTakesIt() {
        var state = pairedState()
        state.controlHandoff = .needsPairing(since: clock.now)
        state.adoptedFromAnotherController = true
        state.historyBeforePairing = .floored
        start(state)

        XCTAssertNil(takeByPairing(serial: Self.pumpSerial))

        XCTAssertTrue(manager.state.controlHandoff.isHolding)
        XCTAssertEqual(manager.state.pumpState.pincode, "654321")
        XCTAssertEqual(manager.state.historyBeforePairing, .held, "what the lender reported before this pairing would be reported again")
        delegateQueue.sync {}
        XCTAssertEqual(delegate.controlBecameReadyCount, 1)
    }

    func testALinkThatComesUpWithoutAKeyIsNotAPairing() {
        var state = pairedState()
        state.controlHandoff = .needsPairing(since: clock.now)
        start(state)
        bluetooth.pairingKey = nil

        let error = takeByPairing(serial: Self.pumpSerial)

        guard case PumpCommError.pumpNotConnected? = error as? PumpCommError else {
            return XCTFail("expected pumpNotConnected, got \(String(describing: error))")
        }
        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
        delegateQueue.sync {}
        XCTAssertEqual(delegate.controlBecameReadyCount, 0)
    }

    func testPairingAnotherPumpTakesNothing() {
        var state = pairedState()
        state.controlHandoff = .needsPairing(since: clock.now)
        start(state)

        let error = takeByPairing(serial: Self.pumpSerial + 1)

        guard case PumpCommError.pairedPumpIsAnother? = error as? PumpCommError else {
            return XCTFail("expected pairedPumpIsAnother, got \(String(describing: error))")
        }
        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
        XCTAssertNil(manager.state.pumpState.derivedSecret)
        XCTAssertEqual(manager.state.lastPumpSerial, Self.pumpSerial)
        XCTAssertFalse(events.contains { $0.type == .replaceComponent(componentType: .pump) })
    }

    func testARefusedCodeLeavesThePumpAwaitingPairing() {
        var state = pairedState()
        state.controlHandoff = .needsPairing(since: clock.now)
        start(state)
        bluetooth.connectError = PumpCommError.pairingCodeRejected

        let error = takeByPairing(serial: Self.pumpSerial)

        guard case PumpCommError.pairingCodeRejected? = error as? PumpCommError else {
            return XCTFail("expected pairingCodeRejected, got \(String(describing: error))")
        }
        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
        XCTAssertTrue(manager.isOnboarded)
    }

    // MARK: - Searching for the pump to pair

    private func scan(named name: String, step: UInt8) -> TandemPumpScan {
        let peripheral = CBPeripheral(identifier: UUID())
        return TandemPumpScan(
            bleIdentifier: peripheral.identifier.uuidString,
            name: name,
            peripheral: peripheral,
            advertisementData: [CBAdvertisementDataManufacturerDataKey: Data([0x00, step])]
        )
    }

    private func search(for timeout: TimeInterval) -> TandemPumpScan? {
        let done = expectation(description: "searchForPumpShowingItsCode")
        var result: TandemPumpScan?
        manager.searchForPumpShowingItsCode(for: timeout) { scan in
            result = scan
            done.fulfill()
        }
        wait(for: [done], timeout: timeout + 5)
        return result
    }

    private func startAdoptedWithNoPeripheral() {
        var state = pairedState()
        state.pumpState.peripheralUuid = nil
        state.controlHandoff = .needsPairing(since: clock.now)
        state.adoptedFromAnotherController = true
        start(state)
    }

    func testASearchTakesAPumpShowingItsCodeWhateverItsName() {
        startAdoptedWithNoPeripheral()
        // The emulator's name ends in digits that are not its serial's, as a pump's may.
        let showingCode = scan(named: "Tandem Mobi 123", step: TandemPumpScan.codePairingStep)
        bluetooth.scanResults = [scan(named: "Tandem Mobi 999", step: 0x10), showingCode]

        XCTAssertEqual(search(for: 5)?.bleIdentifier, showingCode.bleIdentifier)
        XCTAssertEqual(bluetooth.stopScanCount, 1)
    }

    func testASearchTakesAPumpThisDeviceKnowsUnderAnotherIdentifier() {
        var state = pairedState()
        state.controlHandoff = .needsPairing(since: clock.now)
        start(state)
        let showingCode = scan(named: "Tandem Mobi 123", step: TandemPumpScan.codePairingStep)
        bluetooth.scanResults = [showingCode]

        XCTAssertEqual(search(for: 5)?.bleIdentifier, showingCode.bleIdentifier)
    }

    func testASearchEndsWithNoPumpWhenNoneShowsItsCode() {
        startAdoptedWithNoPeripheral()
        bluetooth.scanResults = [scan(named: "Tandem Mobi 123", step: 0x10)]

        XCTAssertNil(search(for: 0.2))
        XCTAssertEqual(bluetooth.stopScanCount, 1)
    }

    func testASearchWithBluetoothOffEndsAtOnce() {
        startAdoptedWithNoPeripheral()
        bluetooth.scanResults = nil

        XCTAssertNil(search(for: 30))
    }

    func testPairingWithoutAScanResultFailsAsNotConnectedWhenNoPumpShowsItsCode() {
        startAdoptedWithNoPeripheral()
        bluetooth.scanResults = []
        let done = expectation(description: "pairToTakeControl")
        var reported: Error?
        manager.pairToTakeControl(code: "654321", searchingFor: 0.2) { error in
            reported = error
            done.fulfill()
        }
        wait(for: [done], timeout: 5)

        guard case PumpCommError.pumpNotConnected? = reported as? PumpCommError else {
            return XCTFail("expected pumpNotConnected, got \(String(describing: reported))")
        }
        XCTAssertTrue(manager.state.controlHandoff.needsPairing)
    }

    #endif
}
