import CoreBluetooth
import Foundation
import LoopKit
@testable import TandemKit
// Package.swift: on Linux the oracles and MockPumpManagerDelegate are compiled into TandemKitTests.
#if os(Linux)
@testable import TandemKitTests
#endif
import XCTest

/// Two controllers and one pump: a phone hands the pump to a watch and takes it back. The emulator, like a
/// Mobi, keeps one pairing key, which each pairing replaces, and refuses a second central. Pairings are
/// staged by seeding a key (`FaketandemHarness.seedLongTermKey`), which replaces the pump's as JPAKE does.
final class DeviceHandoffIntegrationTests: ConformanceTestCase {
    private var watch: FaketandemHarness.Driver?

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = true
    }

    override func tearDownWithError() throws {
        // Before the phone's: the base waits for the pump to see no link, which the watch may hold.
        if let watch {
            let done = ResultBox<Bool>()
            DispatchQueue.global().async {
                watch.bluetooth.deactivate()
                done.set(true)
            }
            _ = try? done.wait("watch teardown", timeout: 40)
        }
        watch = nil
        TandemBluetoothManager.onDemandIdleDelay = .seconds(10)
        try? harness?.client.setState(["basal_cycle_enabled": false])
        try super.tearDownWithError()
    }

    // MARK: - Staging

    private func stagePhone() throws -> FaketandemHarness.Driver {
        try harness.client.setState(["basal_rate": 1.0])
        var state = TandemPumpManagerState(rawValue: [:])
        state.bolusReportLedger = BolusReportLedger(trackingSince: clock.now)
        state.featureFlags[.deviceHandoff] = true
        state.insulinType = .novolog
        state.onboarded = true
        state.basalRateSchedule = try XCTUnwrap(BasalRateSchedule(dailyItems: [RepeatingScheduleValue(startTime: 0, value: 1.0)]))
        let phone = startDriver(state: state)
        try harness.pair(phone)
        _ = try harness.sync(phone)
        try waitForBackfill(phone)
        return phone
    }

    private func waitForBackfill(_ driver: FaketandemHarness.Driver, timeout: TimeInterval = 120) throws {
        let last = try harness.client.snapshot().history.lastSequence
        try IntegrationWait.until("the driver to read the pump's history through \(last)", timeout: timeout) {
            // A manager floored at its pairing reads nothing at or below the floor.
            let bookkeeping = driver.manager.state.historyBackfill
            let through = [bookkeeping?.watermark, bookkeeping?.preServiceThroughSequenceNum].compactMap { $0 }.max()
            return through.map { Int($0) >= last } == true && !driver.manager.historyFetchGate.isBusy
        }
    }

    private func release(_ driver: FaketandemHarness.Driver) throws {
        driver.manager.releaseControl()
        try IntegrationWait.until("the pump to see the releasing controller go", timeout: 30) {
            try !self.harness.client.snapshot().connection.connected
        }
        driver.drainDelegate()
    }

    /// The watch's manager, built from the phone's export as Trio on Watch builds it from a grant.
    private func adoptOnWatch(from phone: FaketandemHarness.Driver) throws -> FaketandemHarness.Driver {
        let export = phone.manager.exportConfiguration()
        let state = try XCTUnwrap(TandemPumpManagerState(adopting: export, localState: nil))
        let adopted = harness.makeDriver(state: state, clock: manualClock)
        watch = adopted
        return adopted
    }

    /// The pump shows its code and the controller pairs: a new key on the pump, which ends the one before.
    private func pairToTake(_ driver: FaketandemHarness.Driver) throws -> Error? {
        let found = ResultBox<TandemPumpScan?>()
        driver.manager.searchForPumpShowingItsCode(for: 15) { found.set($0) }
        let scan = try XCTUnwrap(try found.wait("the search for the pump showing its code", timeout: 20))
        _ = try harness.seedLongTermKey(driver, peripheralId: scan.peripheral.identifier)
        let box = ResultBox<Error?>()
        driver.manager.takeControl(pairingWith: FaketandemHarness.pairingCode, peripheral: scan.peripheral) { box.set($0) }
        let error = try box.wait("the pairing that takes control", timeout: 90)
        driver.drainDelegate()
        return error
    }

    private func bolus(_ driver: FaketandemHarness.Driver, units: Double) throws -> Data {
        let box = ResultBox<PumpManagerError?>()
        driver.manager.enactBolus(decisionId: nil, units: units, activationType: .manualNoRecommendation) { box.set($0) }
        XCTAssertNil(try box.wait("enactBolus completion", timeout: commandTimeout))
        let bolusId = try harness.client.snapshot().bolus.bolusId
        try advanceUntilBolusFinishes(bolusId: bolusId)
        _ = try harness.sync(driver)
        try waitForBackfill(driver)
        return try IntegrationWait.value("the bolus finalized", timeout: 60) {
            driver.bolusEvents.last { $0.dose?.isMutable == false }?.raw
        }
    }

    private func finalizedBolusRaws(_ driver: FaketandemHarness.Driver) -> [Data] {
        var seen = Set<Data>()
        return driver.bolusEvents.filter { $0.dose?.isMutable == false }.map(\.raw).filter { seen.insert($0).inserted }
    }

    /// As a host auditing a loan reads it: a sync, and the history pass behind it.
    private func deliveredTotal(_ driver: FaketandemHarness.Driver) throws -> Double {
        let refreshed = ResultBox<Bool>()
        Task { refreshed.set(await driver.manager.refreshDeliveredUnits()) }
        XCTAssertTrue(try refreshed.wait("the delivered total's refresh", timeout: 120), "the refresh must count through the pump's newest record")
        driver.drainDelegate()
        return try XCTUnwrap(driver.manager.deliveredUnits).units
    }

    private func pairAgain(_ phone: FaketandemHarness.Driver) throws {
        phone.manager.takeControl()
        try IntegrationWait.until("the pump to refuse the phone's replaced key", timeout: 90) {
            phone.manager.state.controlHandoff.needsPairing
        }
        XCTAssertNil(try pairToTake(phone))
    }

    private func logMark() throws -> Int {
        try harness.client.snapshot().requestLog.lastSeq
    }

    // MARK: - Scenarios

    func testAReleasedPumpIsSentNothingAndIsTakenBackWithItsKeyWhenNobodyPaired() throws {
        let phone = try stagePhone()

        try release(phone)
        XCTAssertTrue(phone.manager.isControlReleased)
        XCTAssertEqual(phone.manager.connectionIssue, .handedOff)
        let mark = try logMark()
        let refused = ResultBox<PumpManagerError?>()
        phone.manager.enactBolus(decisionId: nil, units: 0.5, activationType: .manualNoRecommendation) { refused.set($0) }
        guard case let .communication(underlying)? = try refused.wait("the refused bolus", timeout: commandTimeout),
              case PumpCommError.controlReleased? = underlying as? PumpCommError
        else {
            return XCTFail("a bolus on a released pump must be refused as released")
        }
        XCTAssertNil(try harness.sync(phone).flatMap { $0 > clock.now ? $0 : nil })
        XCTAssertFalse(try harness.client.snapshot().connection.connected, "a released controller must not connect")
        XCTAssertTrue(try harness.requestLog(since: mark).filter(\.isRequest).isEmpty)

        phone.manager.takeControl()

        try IntegrationWait.until("the key the pump still holds to take the pump back", timeout: 60) {
            phone.manager.state.controlHandoff.isHolding && phone.manager.state.isConnected
        }
        phone.drainDelegate()
        XCTAssertEqual(phone.delegate.controlBecameReadyCount, 1)
        XCTAssertTrue(phone.manager.isControlReady)
        XCTAssertNil(phone.manager.connectionIssue)
    }

    func testAWatchTakesThePumpByPairingAndThePhoneTakesItBackTheSameWay() throws {
        let phone = try stagePhone()
        let phoneBolus = try bolus(phone, units: 0.4)
        try clock.advanceBoth(seconds: .minutes(2), ticks: 2)

        try release(phone)
        let watch = try adoptOnWatch(from: phone)
        XCTAssertTrue(watch.manager.isOnboarded)
        XCTAssertNil(try harness.sync(watch), "an adopted manager reaches no pump before it pairs")
        XCTAssertFalse(try harness.client.snapshot().connection.connected)

        XCTAssertNil(try pairToTake(watch))
        XCTAssertTrue(watch.manager.state.controlHandoff.isHolding)
        XCTAssertEqual(watch.delegate.controlBecameReadyCount, 1)
        _ = try harness.sync(watch)
        try waitForBackfill(watch)
        XCTAssertTrue(finalizedBolusRaws(watch).isEmpty, "the phone reported its own bolus; the watch must not report it again")

        try clock.advanceBoth(seconds: .minutes(1), ticks: 1)
        let watchBolus = try bolus(watch, units: 0.6)
        XCTAssertNotEqual(watchBolus, phoneBolus)
        try clock.advanceBoth(seconds: .minutes(2), ticks: 2)
        try release(watch)

        // The phone's key is the one the watch's pairing replaced.
        phone.manager.takeControl()
        try IntegrationWait.until("the pump to refuse the phone's replaced key", timeout: 90) {
            phone.manager.state.controlHandoff.needsPairing
        }
        XCTAssertEqual(phone.manager.connectionIssue, .pairedElsewhere)
        XCTAssertTrue(phone.manager.isOnboarded)
        XCTAssertFalse(try harness.client.snapshot().auth.authenticated)

        XCTAssertNil(try pairToTake(phone))
        XCTAssertTrue(phone.manager.state.controlHandoff.isHolding)
        XCTAssertEqual(phone.delegate.controlBecameReadyCount, 1)
        _ = try harness.sync(phone)
        try waitForBackfill(phone)
        let reported = try IntegrationWait.value("the phone to report the watch's bolus from the pump's history", timeout: 120) {
            self.finalizedBolusRaws(phone).contains(watchBolus) ? self.finalizedBolusRaws(phone) : nil
        }
        XCTAssertEqual(reported, [phoneBolus, watchBolus], "each controller's bolus once, under the identity both give it")
        let (loop, trio) = feedOracles()
        loop.assertNoDuplicates()
        trio.assertNoDuplicates()
        XCTAssertEqual(trio.boluses.count, 2, "\(trio.boluses)")

        // A second loan: the watch's key is the one the phone's pairing replaced.
        try clock.advanceBoth(seconds: .minutes(2), ticks: 2)
        _ = try bolus(phone, units: 0.3)
        try clock.advanceBoth(seconds: .minutes(2), ticks: 2)
        try release(phone)
        watch.manager.takeControl()
        try IntegrationWait.until("the pump to refuse the watch's replaced key", timeout: 90) {
            watch.manager.state.controlHandoff.needsPairing
        }
        XCTAssertNil(try pairToTake(watch))
        _ = try harness.sync(watch)
        try waitForBackfill(watch)
        XCTAssertEqual(finalizedBolusRaws(watch), [watchBolus], "what the phone gave between the loans is the phone's to report")
    }

    func testPairingWhileTheReplacedKeyIsStillBeingTriedPairsAfresh() throws {
        let phone = try stagePhone()
        try release(phone)
        let watch = try adoptOnWatch(from: phone)
        XCTAssertNil(try pairToTake(watch))
        _ = try harness.sync(watch)
        try release(watch)

        // As off the harness: the wait for a connect ends before the handshake's wait for its last answer does.
        VirtualPump.connectTimeout = .seconds(3)
        VirtualPump.responseTimeout = .seconds(12)
        let mark = try logMark()
        phone.manager.takeControl()
        // Seeding the next key before this handshake reads its own would hand it the next one.
        try IntegrationWait.until("the pump to leave the phone's replaced key unanswered", timeout: 30) {
            try self.harness.requestsSeen(since: mark).last?.message == "Jpake4KeyConfirmationRequest"
        }

        XCTAssertNil(try pairToTake(phone))

        XCTAssertTrue(phone.manager.state.isConnected, "a pairing reported done must have its own session up")
        XCTAssertTrue(try harness.client.snapshot().auth.authenticated)
        XCTAssertTrue(phone.manager.state.controlHandoff.isHolding)
        XCTAssertEqual(phone.delegate.controlBecameReadyCount, 1)
    }

    func testALentPumpsControllerLearnsItsLenderPairedAgain() throws {
        let phone = try stagePhone()
        try release(phone)
        let watch = try adoptOnWatch(from: phone)
        XCTAssertNil(try pairToTake(watch))
        _ = try harness.sync(watch)

        // The watch's app goes away still holding the pump, and the phone takes it back regardless.
        let persisted = watch.manager.state.rawValue
        try harness.shutDown(watch)
        self.watch = nil
        phone.manager.takeControl()
        try IntegrationWait.until("the pump to refuse the phone's replaced key", timeout: 90) {
            phone.manager.state.controlHandoff.needsPairing
        }
        XCTAssertNil(try pairToTake(phone))
        _ = try harness.sync(phone)
        try release(phone)

        let relaunched = harness.makeDriver(state: TandemPumpManagerState(rawValue: persisted), clock: manualClock)
        self.watch = relaunched
        XCTAssertTrue(relaunched.manager.state.controlHandoff.isHolding)

        try IntegrationWait.until("the watch to learn its pairing was replaced", timeout: 90) {
            relaunched.manager.state.controlHandoff.needsPairing
        }
        XCTAssertEqual(relaunched.manager.connectionIssue, .pairedElsewhere)
        XCTAssertFalse(try harness.client.snapshot().auth.authenticated)
    }

    // MARK: - The loan

    func testTheLendersDeliveredTotalCountsWhatTheBorrowerGave() throws {
        let phone = try stagePhone()
        _ = try bolus(phone, units: 0.4)
        let lent = try deliveredTotal(phone)
        try clock.advanceBoth(seconds: .minutes(2), ticks: 2)

        try release(phone)
        let watch = try adoptOnWatch(from: phone)
        XCTAssertNil(watch.manager.deliveredUnits, "the lender's total is not the borrower's to carry")
        XCTAssertNil(try pairToTake(watch))
        let taken = try deliveredTotal(watch)
        try clock.advanceBoth(seconds: .minutes(1), ticks: 1)
        _ = try bolus(watch, units: 0.6)
        XCTAssertEqual(try deliveredTotal(watch) - taken, 0.6, accuracy: 0.0005, "the borrower counts its own bolus")
        try clock.advanceBoth(seconds: .minutes(2), ticks: 2)
        try release(watch)

        try pairAgain(phone)

        XCTAssertEqual(try deliveredTotal(phone) - lent, 0.6, accuracy: 0.0005, "one refresh after the loan counts all of it")
    }

    func testTheDeliveredTotalCountsTheBasalCyclesOfALoan() throws {
        let phone = try stagePhone()
        try harness.client.setState(["basal_cycle_enabled": true])
        let lent = try deliveredTotal(phone)
        let lentAt = clock.now

        try release(phone)
        let watch = try adoptOnWatch(from: phone)
        XCTAssertNil(try pairToTake(watch))
        _ = try deliveredTotal(watch)
        try clock.advanceBoth(seconds: .minutes(16), ticks: 16)
        _ = try bolus(watch, units: 0.6)
        try clock.advanceBoth(seconds: .minutes(6), ticks: 6)
        try release(watch)

        try pairAgain(phone)

        let basal = clock.now.timeIntervalSince(lentAt) / 3600
        // Each BasalDelivery record counts its whole cycle, so the ends are a cycle apart at most.
        XCTAssertEqual(try deliveredTotal(phone) - lent, 0.6 + basal, accuracy: 0.09)
    }

    func testAReleaseIsRefusedUntilTheBolusThisControllerStartedHasEnded() throws {
        let phone = try stagePhone()
        let started = ResultBox<PumpManagerError?>()
        phone.manager.enactBolus(decisionId: nil, units: 1.0, activationType: .manualNoRecommendation) { started.set($0) }
        XCTAssertNil(try started.wait("enactBolus completion", timeout: commandTimeout))
        let bolusId = try harness.client.snapshot().bolus.bolusId

        phone.manager.releaseControl()

        XCTAssertEqual(phone.manager.releaseRefusal, .bolusIsRunning)
        XCTAssertFalse(phone.manager.isControlReleased)
        XCTAssertTrue(try harness.client.snapshot().connection.connected, "a refused release keeps the link")

        try advanceUntilBolusFinishes(bolusId: bolusId)
        _ = try harness.sync(phone)
        try waitForBackfill(phone)
        XCTAssertNil(phone.manager.releaseRefusal)
        try release(phone)
        XCTAssertTrue(phone.manager.isControlReleased)
        XCTAssertEqual(finalizedBolusRaws(phone).count, 1)
    }

    func testOnDemandTheLinkIsUpOnlyWhileThereIsSomethingToSend() throws {
        let phone = try stagePhone()
        TandemBluetoothManager.onDemandIdleDelay = .seconds(2)
        phone.manager.setConnectsOnDemand(true)

        XCTAssertNotNil(try harness.sync(phone))
        try IntegrationWait.until("the idle link to drop", timeout: 30) {
            try !self.harness.client.snapshot().connection.connected
        }
        try clock.advanceBoth(seconds: .minutes(1), ticks: 1)
        let mark = try logMark()
        Thread.sleep(forTimeInterval: 8)
        XCTAssertFalse(try harness.client.snapshot().connection.connected, "nothing reconnects on its own")
        XCTAssertTrue(try harness.requestLog(since: mark).filter(\.isRequest).isEmpty)

        let read = ResultBox<Date?>()
        phone.manager.readStatusIfOlder(than: 30) { read.set($0) }
        XCTAssertNotNil(try read.wait("the status read", timeout: 120))
        XCTAssertFalse(try harness.requestLog(since: mark).filter(\.isRequest).isEmpty, "an old status is read from the pump")
        phone.manager.releaseLink()
        try IntegrationWait.until("the released link to drop", timeout: 10) {
            try !self.harness.client.snapshot().connection.connected
        }

        try clock.advanceBoth(seconds: .minutes(1), ticks: 1)
        _ = try bolus(phone, units: 0.3)
        try IntegrationWait.until("the link to drop after the bolus", timeout: 30) {
            try !self.harness.client.snapshot().connection.connected
        }
        XCTAssertEqual(finalizedBolusRaws(phone).count, 1)
    }
}
