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
        try super.tearDownWithError()
    }

    // MARK: - Staging

    private func stagePhone() throws -> FaketandemHarness.Driver {
        try harness.client.setState(["basal_rate": 1.0])
        var state = TandemPumpManagerState(rawValue: [:])
        state.bolusReportLedger = BolusReportLedger(trackingSince: clock.now)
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
}
