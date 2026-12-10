@testable import TandemKit
import XCTest

/// Ported from pumpX2's `TempRateCompletedHistoryLogTest`.
final class TempRateCompletedHistoryLogTests: XCTestCase {
    func testTempRateCompletedHistoryLog1() {
        let expected = TempRateCompletedHistoryLog(
            pumpTimeSec: 579784686,
            sequenceNum: 449606,
            stopReason: 3,
            tempRateId: 21,
            timeLeft: 0
        ).withHeaderHighNibble(1)

        let parsed = HistoryLogMessageTester.testSingle(
            "0f10eecf8e2246dc060003001500000000000000000000000000",
            expected
        )
        MessageTester.assertHexEquals(expected.cargo, parsed.cargo)
        XCTAssertEqual(parsed.stopReason, 3)
        XCTAssertEqual(parsed.tempRateId, 21)
    }

    func testBuiltCargoParsesBackToItsFields() {
        let built = TempRateCompletedHistoryLog(pumpTimeSec: 579784686, sequenceNum: 449606, stopReason: 8, tempRateId: 21, timeLeft: 1200)

        let parsed = TempRateCompletedHistoryLog(cargo: built.cargo)

        XCTAssertEqual(parsed.stopReason, 8)
        XCTAssertEqual(parsed.tempRateId, 21)
        XCTAssertEqual(parsed.timeLeft, 1200)
        XCTAssertEqual(parsed.sequenceNum, 449606)
        MessageTester.assertHexEquals(built.cargo, parsed.cargo)
    }
}
