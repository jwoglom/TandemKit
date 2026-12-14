@testable import TandemKit
import XCTest

final class PumpDeliveryTotalTests: XCTestCase {
    private static let serial: UInt32 = 246_810
    private static let readAt = Date(timeIntervalSinceReferenceDate: 700_000_000)

    private func total(after sequenceNum: UInt32 = 100) -> PumpDeliveryTotal {
        PumpDeliveryTotal(pumpSerial: Self.serial, startingAfter: sequenceNum, readAt: Self.readAt)
    }

    private func cycle(_ sequenceNum: UInt32, at pumpTimeSec: UInt32, rate: Int) -> BasalDeliveryHistoryLog {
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

    private func bolus(_ sequenceNum: UInt32, id: Int, delivered: Float) -> BolusCompletedHistoryLog {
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

    private func suspend(_ sequenceNum: UInt32, at pumpTimeSec: UInt32) -> PumpingSuspendedHistoryLog {
        PumpingSuspendedHistoryLog(pumpTimeSec: pumpTimeSec, sequenceNum: sequenceNum, preSuspendState: 0, insulinAmount: 0, reasonId: 0, rpaTimeout: 0)
    }

    func testABolusCountsAtWhatItDeliveredInMilliunits() {
        var total = total()

        total.count([bolus(101, id: 7, delivered: 0.9), bolus(102, id: 8, delivered: 1.041)])

        XCTAssertEqual(total.bolusMilliunits, 1941)
        XCTAssertEqual(total.units, 1.941, accuracy: 1e-9)
        XCTAssertEqual(total.throughSequenceNum, 102)
        XCTAssertTrue(total.hasCounted(bolusId: 8))
    }

    func testAnExtendedPartCountsAtItsOwnRecord() {
        var total = total()

        total.count([BolexCompletedHistoryLog(
            pumpTimeSec: 1000,
            sequenceNum: 101,
            completionStatus: 3,
            bolusId: 7,
            iob: 0,
            insulinDelivered: 0.5,
            insulinRequested: 2
        )])

        XCTAssertEqual(total.bolusMilliunits, 500)
    }

    func testACycleCountsFiveMinutesAtItsCommandedRate() {
        var total = total()

        total.count([cycle(101, at: 1000, rate: 1200), cycle(102, at: 1300, rate: 600)])

        XCTAssertEqual(total.units, 0.1 + 0.05, accuracy: 1e-9)
    }

    func testACycleCutShortByTheNextCountsOnlyUpToIt() {
        var total = total()

        total.count([cycle(101, at: 1000, rate: 1200), cycle(102, at: 1120, rate: 0)])

        XCTAssertEqual(total.units, 1.2 * 120 / 3600, accuracy: 1e-9)
    }

    func testASuspendEndsTheCycleItFallsIn() {
        var total = total()

        total.count([cycle(101, at: 1000, rate: 1200), suspend(102, at: 1060)])
        // The pump writes no cycle while suspended, and the suspend closed the last one for good.
        total.count([cycle(103, at: 4000, rate: 1200)])

        XCTAssertEqual(total.units, 1.2 * 60 / 3600 + 0.1, accuracy: 1e-9)
    }

    func testACycleStaysWholeAcrossAPassUntilALaterRecordCutsIt() {
        var total = total()
        total.count([cycle(101, at: 1000, rate: 1200)])
        XCTAssertEqual(total.units, 0.1, accuracy: 1e-9)

        var restored = PumpDeliveryTotal(rawValue: total.rawValue)
        restored?.count([cycle(102, at: 1150, rate: 1200)])

        XCTAssertEqual(restored?.units ?? 0, 1.2 * 150 / 3600 + 0.1, accuracy: 1e-9)
    }

    func testTheCycleInProgressAtTheReadCountsOnlyTheSecondsItHadRun() {
        var total = total()
        total.count([cycle(101, at: 1000, rate: 1200), cycle(102, at: 1300, rate: 1200)])

        total.markRead(at: Self.readAt, pumpTimeSec: 1390)

        XCTAssertEqual(total.units, 0.1 + 1.2 * 90 / 3600, accuracy: 1e-9)
    }

    func testTheCycleInProgressAtOneReadIsWholeOnceTheNextRecordIsCounted() {
        var total = total()
        total.count([cycle(101, at: 1000, rate: 1200)])
        total.markRead(at: Self.readAt, pumpTimeSec: 1090)

        total.count([cycle(102, at: 1300, rate: 600)])
        total.markRead(at: Self.readAt.addingTimeInterval(300), pumpTimeSec: 1300)

        XCTAssertEqual(total.units, 0.1, accuracy: 1e-9)
    }

    func testACycleWhoseNextRecordIsLateAtTheReadCountsWhole() {
        var total = total()
        total.count([cycle(101, at: 1000, rate: 1200)])

        total.markRead(at: Self.readAt, pumpTimeSec: 1420)

        XCTAssertEqual(total.units, 0.1, accuracy: 1e-9)
    }

    func testAReadOnAClockBehindTheCyclesStartLeavesItWhole() {
        var total = total()
        total.count([cycle(101, at: 5000, rate: 1200)])

        total.markRead(at: Self.readAt, pumpTimeSec: 1400)

        XCTAssertEqual(total.units, 0.1, accuracy: 1e-9)
    }

    func testASuspendedPumpHasNoCycleInProgressAtTheRead() {
        var total = total()
        total.count([cycle(101, at: 1000, rate: 1200), suspend(102, at: 1060)])

        total.markRead(at: Self.readAt, pumpTimeSec: 1100)

        XCTAssertEqual(total.units, 1.2 * 60 / 3600, accuracy: 1e-9)
    }

    func testAClockSetInsideACycleLeavesItWhole() {
        var total = total()

        total.count([cycle(101, at: 5000, rate: 1200), cycle(102, at: 1400, rate: 1200)])

        XCTAssertEqual(total.units, 0.2, accuracy: 1e-9)
    }

    func testARateThePumpDoesNotHaveCountsNothing() {
        var total = total()

        total.count([cycle(101, at: 1000, rate: PumpBasalTimeline.notAvailable)])

        XCTAssertEqual(total.basalMilliunitSeconds, 0)
    }

    func testRecordsAlreadyCountedAreSkipped() {
        var total = total()
        let records = [bolus(101, id: 7, delivered: 1), bolus(102, id: 8, delivered: 2)]
        total.count(records)

        total.count(records + [bolus(103, id: 9, delivered: 0.5)])

        XCTAssertEqual(total.bolusMilliunits, 3500)
    }

    func testTheCountSurvivesBeingSaved() {
        var total = total(after: UInt32.max - 10)
        total.count([cycle(UInt32.max - 9, at: UInt32.max - 400, rate: 1200), bolus(UInt32.max - 8, id: 65535, delivered: 25)])
        total.markRead(at: Self.readAt, pumpTimeSec: UInt32.max - 100)

        XCTAssertEqual(PumpDeliveryTotal(rawValue: total.rawValue), total)
    }
}
