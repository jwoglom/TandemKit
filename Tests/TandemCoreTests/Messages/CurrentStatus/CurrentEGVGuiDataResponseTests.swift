@testable import TandemKit
import XCTest

/// Swift port of pumpX2's `CurrentEGVGuiDataResponseTest`.
final class CurrentEGVGuiDataResponseTests: XCTestCase {
    func testCurrentEGVGuiDataResponseNoCGM() {
        let expected = CurrentEGVGuiDataResponse(
            bgReadingTimestampSeconds: 0,
            cgmReading: 0,
            egvStatusId: CurrentEGVGuiDataResponse.EGVStatus.UNAVAILABLE.rawValue,
            trendRate: 0
        )

        let parsed: CurrentEGVGuiDataResponse = MessageTester.test(
            "000323030800000000000004007b52",
            3,
            1,
            .CURRENT_STATUS_CHARACTERISTICS,
            expected
        )

        MessageTester.assertHexEquals(expected.cargo, parsed.cargo)
        XCTAssertEqual(.UNAVAILABLE, parsed.egvStatus)
    }

    func testFallingTrendRateIsNegative() {
        let expected = CurrentEGVGuiDataResponse(
            bgReadingTimestampSeconds: 471_039_176,
            cgmReading: 123,
            egvStatusId: CurrentEGVGuiDataResponse.EGVStatus.VALID.rawValue,
            trendRate: -1
        )

        let parsed: CurrentEGVGuiDataResponse = MessageTester.test(
            "0032233208c87c131c7b0001ff5eb5",
            50,
            1,
            .CURRENT_STATUS_CHARACTERISTICS,
            expected
        )

        MessageTester.assertHexEquals(expected.cargo, parsed.cargo)
        XCTAssertEqual(123, parsed.cgmReading)
        XCTAssertEqual(-1, parsed.trendRate)
    }

    func testFallingTrendRateIsNegativeAt122() {
        let expected = CurrentEGVGuiDataResponse(
            bgReadingTimestampSeconds: 471_039_474,
            cgmReading: 122,
            egvStatusId: CurrentEGVGuiDataResponse.EGVStatus.VALID.rawValue,
            trendRate: -1
        )

        let parsed: CurrentEGVGuiDataResponse = MessageTester.test(
            "004c234c08f27d131c7a0001ff5e4a",
            76,
            1,
            .CURRENT_STATUS_CHARACTERISTICS,
            expected
        )

        MessageTester.assertHexEquals(expected.cargo, parsed.cargo)
        XCTAssertEqual(-1, parsed.trendRate)
    }

    func testTrendRateRoundTripsAcrossTheSignedByteRange() {
        for trendRate in -128 ... 127 {
            let built = CurrentEGVGuiDataResponse(
                bgReadingTimestampSeconds: 0,
                cgmReading: 100,
                egvStatusId: CurrentEGVGuiDataResponse.EGVStatus.VALID.rawValue,
                trendRate: trendRate
            )
            XCTAssertEqual(trendRate, CurrentEGVGuiDataResponse(cargo: built.cargo).trendRate)
        }
    }
}
