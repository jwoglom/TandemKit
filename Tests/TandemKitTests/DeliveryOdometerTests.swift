import LoopKit
@testable import TandemKit
import XCTest

/// The delivered total a controller audits a hand-off against, counted from the pump's history.
@available(macOS 13.0, iOS 14.0, *) final class DeliveryOdometerTests: XCTestCase {
    private static let pumpSerial: UInt32 = 246_810

    private var bluetooth: StubPumpBluetooth!
    private var clock: ManualClock!
    private var manager: TandemPumpManager!
    private var serial: HistoryLogSyncIdentifier.PumpSerial!

    override func setUp() {
        super.setUp()
        bluetooth = StubPumpBluetooth()
        clock = ManualClock(Date(timeIntervalSinceReferenceDate: 700_000_000))
        let schedule = BasalRateSchedule(dailyItems: [RepeatingScheduleValue(startTime: 0, value: 1.0)])!
        var state = TandemPumpManagerState(basalRateSchedule: schedule, maxBasalRateUnitsPerHour: 3, maxBolusUnits: 8)
        state.featureFlags[.deviceHandoff] = true
        state.onboarded = true
        state.pumpState.derivedSecret = Data(repeating: 0x5A, count: 32)
        state.pumpState.pumpSerial = Self.pumpSerial
        state.isConnected = true
        manager = TandemPumpManager(state: state, bluetooth: bluetooth, clock: clock)
        serial = manager.historyLogStoreSerial
    }

    override func tearDown() {
        manager = nil
        clock = nil
        bluetooth = nil
        super.tearDown()
    }

    private func cycle(_ sequenceNum: UInt32, at pumpTimeSec: UInt32, rate: Int = 1200) -> HistoryLog {
        BasalDeliveryHistoryLog(
            pumpTimeSec: pumpTimeSec,
            sequenceNum: sequenceNum,
            commandedRateSource: BasalDeliveryHistoryLog.CommandedRateSource.profile.rawValue,
            commandedRate: rate,
            profileBasalRate: rate,
            algorithmRate: 0,
            tempRate: 0
        )
    }

    private func bolus(_ sequenceNum: UInt32, id: Int, delivered: Float) -> HistoryLog {
        BolusCompletedHistoryLog(
            pumpTimeSec: 1000,
            sequenceNum: sequenceNum,
            completionStatusId: 3,
            bolusId: id,
            iob: 0,
            insulinDelivered: delivered,
            insulinRequested: delivered
        )
    }

    private func pass(
        storing logs: [HistoryLog] = [],
        covering covered: ClosedRange<UInt32>,
        pumpEnd: UInt32? = nil,
        deepBackfillComplete: Bool = false,
        clock anchor: PumpClockAnchor? = nil
    ) {
        manager.storeHistoryLogs(logs, now: clock.now)
        manager.advanceDeliveryOdometer(
            after: HistoryBackfillCoordinator.TickOutcome(
                bookkeeping: HistoryBackfillState(pumpSerial: Self.pumpSerial, watermark: covered.upperBound),
                rangesRead: [covered],
                sessionCovered: covered,
                isDeepBackfillComplete: deepBackfillComplete,
                emitFloor: .distantPast,
                startedAt: clock.now,
                pumpSequenceRange: 1 ... (pumpEnd ?? covered.upperBound),
                clock: anchor.map { .anchor($0) } ?? .notTaken
            ),
            pumpSerial: serial
        )
    }

    private func pumpClock(_ pumpTimeSec: UInt32, secondsBeforeThePass: TimeInterval = 0) -> PumpClockAnchor {
        PumpClockAnchor(sequenceNum: 0, pumpTimeSec: pumpTimeSec, phoneDate: clock.now.addingTimeInterval(-secondsBeforeThePass))
    }

    private func startCounting(at sequenceNum: UInt32 = 100) {
        pass(storing: [cycle(sequenceNum, at: 700)], covering: sequenceNum ... sequenceNum)
    }

    func testNoTotalBeforeAHistoryPassHasReadThePumpsNewestRecord() {
        XCTAssertNil(manager.deliveredUnits)

        pass(storing: [cycle(100, at: 700)], covering: 100 ... 100, pumpEnd: 140)

        XCTAssertNil(manager.deliveredUnits)
    }

    func testTheCountStartsAtThePumpsNewestRecordWithNothing() {
        startCounting()

        XCTAssertEqual(manager.deliveredUnits?.units, 0)
        XCTAssertEqual(manager.deliveredUnits?.at, clock.now)
        XCTAssertEqual(manager.deliveryPulseUnits, 0.001)
    }

    func testALaterPassAddsWhatThePumpDeliveredSince() {
        startCounting()
        clock.advance(by: .minutes(10))

        pass(storing: [cycle(101, at: 1000), bolus(102, id: 7, delivered: 1.5), cycle(103, at: 1300)], covering: 100 ... 103)

        XCTAssertEqual(manager.deliveredUnits?.units, 1.7)
        XCTAssertEqual(manager.deliveredUnits?.at, clock.now)
        XCTAssertEqual(TandemPumpManagerState(rawValue: manager.rawState).deliveryOdometer, manager.state.deliveryOdometer)
    }

    func testTheCycleInProgressCountsForTheSecondsItHadRunByThePassesClockRead() {
        startCounting()
        clock.advance(by: .minutes(10))

        pass(storing: [cycle(101, at: 1000), cycle(102, at: 1300)], covering: 100 ... 102, clock: pumpClock(1390))

        XCTAssertEqual(manager.deliveredUnits?.units, 0.13)
        XCTAssertEqual(TandemPumpManagerState(rawValue: manager.rawState).deliveryOdometer, manager.state.deliveryOdometer)
    }

    func testAClockReadTakenBeforeThePassIsCarriedToItsStart() {
        startCounting()
        clock.advance(by: .minutes(10))

        pass(storing: [cycle(101, at: 1000)], covering: 100 ... 101, clock: pumpClock(1060, secondsBeforeThePass: 30))

        XCTAssertEqual(manager.deliveredUnits?.units, 0.03)
    }

    func testAPassWithNothingNewCountsWhatTheCycleInProgressRanSince() {
        startCounting()
        pass(storing: [cycle(101, at: 1000)], covering: 100 ... 101, clock: pumpClock(1030))
        XCTAssertEqual(manager.deliveredUnits?.units, 0.01)
        clock.advance(by: .minutes(2))

        pass(covering: 100 ... 101, clock: pumpClock(1150))

        XCTAssertEqual(manager.deliveredUnits?.units, 0.05)
    }

    func testAPassWithNoClockReadCountsTheCycleInProgressWhole() {
        startCounting()
        clock.advance(by: .minutes(10))

        pass(storing: [cycle(101, at: 1000)], covering: 100 ... 101)

        XCTAssertEqual(manager.deliveredUnits?.units, 0.1)
    }

    func testAPassWithNothingNewMovesOnlyTheReadTime() {
        startCounting()
        pass(storing: [bolus(101, id: 7, delivered: 1.5)], covering: 100 ... 101)
        clock.advance(by: .minutes(5))

        pass(covering: 100 ... 101)

        XCTAssertEqual(manager.deliveredUnits?.units, 1.5)
        XCTAssertEqual(manager.deliveredUnits?.at, clock.now)
    }

    private func passReadingNothing(pumpEnd: UInt32, floor: UInt32?) {
        var bookkeeping = HistoryBackfillState(pumpSerial: Self.pumpSerial, watermark: pumpEnd)
        bookkeeping.preServiceThroughSequenceNum = floor
        manager.advanceDeliveryOdometer(
            after: HistoryBackfillCoordinator.TickOutcome(
                bookkeeping: bookkeeping,
                rangesRead: [],
                sessionCovered: nil,
                isDeepBackfillComplete: true,
                emitFloor: .distantPast,
                startedAt: clock.now,
                pumpSequenceRange: 1 ... pumpEnd
            ),
            pumpSerial: serial
        )
    }

    func testTheCountStartsAtAFloorThatHoldsThePumpsNewestRecord() {
        // As right after a pairing, when everything in the pump is from before it.
        passReadingNothing(pumpEnd: 140, floor: 140)

        XCTAssertEqual(manager.deliveredUnits?.units, 0)
        XCTAssertEqual(manager.state.deliveryOdometer?.throughSequenceNum, 140)
    }

    func testNoCountStartsFromAPassThatReadNothingAboveTheFloor() {
        passReadingNothing(pumpEnd: 140, floor: 120)

        XCTAssertNil(manager.deliveredUnits)
    }

    func testAPassWithNothingToReadMovesTheReadTimeOfATotalAtThePumpsNewestRecord() {
        startCounting(at: 140)
        clock.advance(by: .minutes(5))

        passReadingNothing(pumpEnd: 140, floor: nil)

        XCTAssertEqual(manager.deliveredUnits?.at, clock.now)
    }

    func testAPassThatStopsShortOfThePumpsNewestRecordCountsNothing() {
        startCounting()
        let before = manager.deliveredUnits?.at
        clock.advance(by: .minutes(5))

        pass(storing: [bolus(101, id: 7, delivered: 1.5)], covering: 100 ... 101, pumpEnd: 120)

        XCTAssertEqual(manager.deliveredUnits?.units, 0)
        XCTAssertEqual(manager.deliveredUnits?.at, before)
    }

    func testTheCountWaitsForRecordsTheStoreDoesNotHoldYet() {
        startCounting()
        let before = manager.deliveredUnits?.at
        clock.advance(by: .minutes(5))

        // As after a relaunch: the session's store starts at the pump's newest records and walks back.
        pass(storing: [bolus(105, id: 8, delivered: 2)], covering: 105 ... 105)

        XCTAssertEqual(manager.deliveredUnits?.units, 0)
        XCTAssertEqual(manager.deliveredUnits?.at, before)

        pass(storing: [bolus(101, id: 7, delivered: 1.5), cycle(102, at: 1000), cycle(103, at: 1300), cycle(104, at: 1600)], covering: 101 ... 105)

        XCTAssertEqual(manager.deliveredUnits?.units, 3.8)
    }

    func testTheCountStartsOverWhenTheWalkEndsShortOfWhereItStopped() {
        startCounting()
        pass(storing: [bolus(101, id: 7, delivered: 1.5)], covering: 100 ... 101)
        clock.advance(by: .hours(30))

        pass(storing: [bolus(500, id: 9, delivered: 2)], covering: 500 ... 500, deepBackfillComplete: true)

        XCTAssertEqual(manager.deliveredUnits?.units, 0, "a total with a hole in it is no total")
        XCTAssertEqual(manager.state.deliveryOdometer?.throughSequenceNum, 500)
    }

    func testABolusUnderWayCountsAtThePumpsRateUntilItsRecordIsRead() {
        startCounting()
        manager.noteBolusUnderWay(CurrentBolusStatusResponse(
            statusId: CurrentBolusStatusResponse.CurrentBolusStatus.delivering.rawValue,
            bolusId: 7,
            timestamp: 0,
            requestedVolume: 5000,
            bolusSourceId: 0,
            bolusTypeBitmask: 0
        ))
        let started = clock.now
        clock.advance(by: 30)
        pass(covering: 100 ... 100)

        let rate = 1 / manager.estimatedDuration(toBolus: 1)
        XCTAssertEqual(manager.deliveredUnits?.units ?? 0, 30 * rate, accuracy: 0.001)
        XCTAssertEqual(manager.bolusUnderWayEndsAt, started.addingTimeInterval(manager.estimatedDuration(toBolus: 5)))

        clock.advance(by: .minutes(5))
        pass(storing: [bolus(101, id: 7, delivered: 5)], covering: 100 ... 101)

        XCTAssertEqual(manager.deliveredUnits?.units, 5, "its record replaces the estimate while the last status read still shows it")
    }

    func testABolusStatusWithNoneRunningEndsTheBolusUnderWay() {
        manager.noteBolusUnderWay(CurrentBolusStatusResponse(statusId: 1, bolusId: 7, timestamp: 0, requestedVolume: 5000, bolusSourceId: 0, bolusTypeBitmask: 0))
        XCTAssertNotNil(manager.bolusUnderWayEndsAt)

        manager.noteBolusUnderWay(CurrentBolusStatusResponse(statusId: 0, bolusId: 0, timestamp: 0, requestedVolume: 0, bolusSourceId: 0, bolusTypeBitmask: 0))

        XCTAssertNil(manager.bolusUnderWayEndsAt)
    }

    func testNothingIsCountedWhileHandOffHasNeverBeenOn() {
        manager.state.featureFlags[.deviceHandoff] = false

        startCounting()

        XCTAssertNil(manager.state.deliveryOdometer)
    }

    func testATotalAlreadyStartedIsKeptUpWithHandOffTurnedOff() {
        startCounting()
        manager.state.featureFlags[.deviceHandoff] = false

        pass(storing: [bolus(101, id: 7, delivered: 1.5)], covering: 100 ... 101)

        XCTAssertEqual(manager.deliveredUnits?.units, 1.5)
    }

    func testAManagerBuiltFromAnExportCountsWithHandOffOff() {
        manager.state.featureFlags[.deviceHandoff] = false
        manager.state.adoptedFromAnotherController = true

        startCounting()

        XCTAssertEqual(manager.deliveredUnits?.units, 0)
    }

    func testAnotherPumpsTotalIsNotThisPumps() {
        startCounting()

        manager.state.pumpState.pumpSerial = Self.pumpSerial + 1

        XCTAssertNil(manager.deliveredUnits)
    }

    func testTheExportCarriesTheTotal() {
        startCounting()
        pass(storing: [bolus(101, id: 7, delivered: 1.5)], covering: 100 ... 101)

        XCTAssertEqual(manager.exportConfiguration().deliveredUnits, 1.5)
        XCTAssertNil(TandemPumpManagerState(rawValue: manager.exportConfiguration().state).deliveryOdometer, "a borrower counts its own")
    }
}
