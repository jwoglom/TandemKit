@testable import TandemKit
import XCTest

final class PumpVersionResponseTests: XCTestCase {
    func testPumpVersionResponse_TslimX2() {
        let expected = PumpVersionResponse(
            armSwVer: 105_900,
            mspSwVer: 105_900,
            configABits: 0,
            configBBits: 0,
            serialNum: 90_556_643,
            partNum: 1_005_279,
            pumpRev: "0",
            pcbaSN: 1_088_111_696,
            pcbaRev: "A",
            modelNum: 1_000_354
        )

        let parsed: PumpVersionResponse = MessageTester.test(
            "0003550330ac9d0100ac9d01000000000000000000e3c86505df560f0030000000000000005044db404100000000000000a2430f008722",
            3,
            3,
            .CURRENT_STATUS_CHARACTERISTICS,
            expected
        )

        MessageTester.assertHexEquals(expected.cargo, parsed.cargo)
        XCTAssertEqual(90_556_643, parsed.serialNum)
        XCTAssertEqual("A", parsed.pcbaRev)
        XCTAssertEqual(.TSLIM_X2, parsed.pumpModel)
    }

    func testPumpVersionResponse_Mobi() {
        let expected = PumpVersionResponse(
            armSwVer: 3_628_697_757,
            mspSwVer: 0,
            configABits: 0,
            configBBits: 0,
            serialNum: 1_226_976,
            partNum: 1_013_045,
            pumpRev: "0",
            pcbaSN: 232_700_077,
            pcbaRev: "0",
            modelNum: 1_004_000
        )

        let parsed: PumpVersionResponse = MessageTester.test(
            "001e551e309d8849d8000000000000000000000000e0b8120035750f003000000000000000adb8de0d3000000000000000e0510f00d0e6",
            30,
            3,
            .CURRENT_STATUS_CHARACTERISTICS,
            expected
        )

        MessageTester.assertHexEquals(expected.cargo, parsed.cargo)
        XCTAssertEqual(3_628_697_757, parsed.armSwVer)
        XCTAssertEqual(1_226_976, parsed.serialNum)
        XCTAssertEqual(1_013_045, parsed.partNum)
        XCTAssertEqual("0", parsed.pumpRev)
        XCTAssertEqual(232_700_077, parsed.pcbaSN)
        XCTAssertEqual(.MOBI, parsed.pumpModel)
    }
}
