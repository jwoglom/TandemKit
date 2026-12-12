@testable import TandemKit
import XCTest

/// Ported from pumpX2's `TempRateActivatedHistoryLogTest`.
final class TempRateActivatedHistoryLogTests: XCTestCase {
    func testTempRateActivatedHistoryLog1() {
        let expected = TempRateActivatedHistoryLog(
            pumpTimeSec: 579777478,
            sequenceNum: 449311,
            percent: 50.0,
            durationMilliseconds: 7200000.0,
            unknown18: 2,
            tempRateId: 21
        ).withHeaderHighNibble(1)

        let parsed = HistoryLogMessageTester.testSingle(
            "0210c6b38e221fdb06000000484200badb4a0200150000000000",
            expected
        )
        MessageTester.assertHexEquals(expected.cargo, parsed.cargo)
        XCTAssertEqual(parsed.unknown18, 2)
        XCTAssertEqual(parsed.tempRateId, 21)
    }

    func testABuiltRecordParsesBackToItsFields() {
        let built = TempRateActivatedHistoryLog(
            pumpTimeSec: 579777478,
            sequenceNum: 449311,
            percent: 150,
            durationMilliseconds: 1_800_000,
            unknown18: 2,
            tempRateId: 4248,
            unknown22: 11.5
        )

        let parsed = TempRateActivatedHistoryLog(cargo: built.cargo)

        XCTAssertEqual(parsed.percent, 150)
        XCTAssertEqual(parsed.durationMilliseconds, 1_800_000)
        XCTAssertEqual(parsed.unknown18, 2)
        XCTAssertEqual(parsed.tempRateId, 4248)
        XCTAssertEqual(parsed.unknown22, 11.5)
        MessageTester.assertHexEquals(built.cargo, parsed.cargo)
    }

    func testOmittedUnknownFieldsBuildAsZero() {
        let built = TempRateActivatedHistoryLog(pumpTimeSec: 1, sequenceNum: 2, percent: 50, durationMilliseconds: 60_000, tempRateId: 21)

        let parsed = TempRateActivatedHistoryLog(cargo: built.cargo)

        XCTAssertEqual(parsed.unknown18, 0)
        XCTAssertEqual(parsed.tempRateId, 21)
        XCTAssertEqual(parsed.unknown22, 0)
    }
}
