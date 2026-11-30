@testable import TandemKit
import XCTest

/// Swift port of pumpX2's `CgmCalibrationGxHistoryLogTest`.
final class CgmCalibrationGxHistoryLogTests: XCTestCase {
    func testValueIsAFourByteUint32() {
        let expected = CgmCalibrationGxHistoryLog(pumpTimeSec: 1000, sequenceNum: 5, value: 0x0001_2345)

        XCTAssertEqual(
            Data(hexadecimalString: "d200e80300000500000045230100000000000000000000000000"),
            expected.cargo
        )

        let parsed = HistoryLogParser.parse(expected.cargo)
        guard let parsedRes = parsed as? CgmCalibrationGxHistoryLog else {
            XCTFail("parsed \(type(of: parsed)), expected CgmCalibrationGxHistoryLog")
            return
        }

        MessageTester.assertHexEquals(expected.cargo, parsedRes.cargo)
        XCTAssertEqual(1000, parsedRes.pumpTimeSec)
        XCTAssertEqual(5, parsedRes.sequenceNum)
        XCTAssertEqual(0x0001_2345, parsedRes.value)
    }
}
