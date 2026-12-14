import Foundation
@testable import TandemKit
import XCTest

final class JpakeAuthBuilderTests: XCTestCase {
    func testPairingCodeConversion() throws {
        let bytes = JpakeAuthBuilder.pairingCodeToBytes("123456")
        XCTAssertEqual(bytes, Data([49, 50, 51, 52, 53, 54]))
    }

    func testInitialStep() throws {
        XCTAssertEqual(JpakeAuthBuilder.decideInitialStep(derivedSecret: nil), .BOOTSTRAP_INITIAL)
        XCTAssertEqual(JpakeAuthBuilder.decideInitialStep(derivedSecret: Data([1])), .CONFIRM_INITIAL)
    }

    func testNextRequestBootstrap() throws {
        let builder = JpakeAuthBuilder.initializeWithPairingCode("123456")
        let next = try XCTUnwrap(builder.nextRequest())
        let request = try XCTUnwrap(next as? Jpake1aRequest)
        XCTAssertEqual(request.centralChallenge.count, 165)
        XCTAssertTrue(type(of: next).responseType is Jpake1aResponse.Type)
        XCTAssertEqual(builder.step, .ROUND_1A_SENT)
    }

    /// Answers the builder's five requests as a pump holding `pumpCode` would.
    private func pair(code: String, pumpCode: String) throws -> JpakeAuthBuilder {
        let builder = JpakeAuthBuilder.initializeWithPairingCode(code)
        let pump = EcJpakeSession<NativeJpakeCurve>(
            role: .server,
            password: JpakeAuthBuilder.pairingCodeToBytes(pumpCode),
            random: JpakeAuthBuilder.defaultRandom
        )

        let pumpFrames = try XCTUnwrap(JpakeRound1Framing.splitRound1(pump.getRound1()))
        let oneA = try XCTUnwrap(builder.nextRequest() as? Jpake1aRequest)
        builder.processResponse(Jpake1aResponse(appInstanceId: 0, centralChallengeHash: pumpFrames.first))
        let oneB = try XCTUnwrap(builder.nextRequest() as? Jpake1bRequest)
        builder.processResponse(Jpake1bResponse(appInstanceId: 0, centralChallengeHash: pumpFrames.second))
        pump.readRound1(JpakeRound1Framing.joinRound1(first: oneA.centralChallenge, second: oneB.centralChallenge))

        let two = try XCTUnwrap(builder.nextRequest() as? Jpake2Request)
        // A round 2 whose scalar came out a byte short is zero-padded to the cargo's fixed size.
        var pumpRound2 = pump.getRound2()
        pumpRound2.append(Data(count: 168 - pumpRound2.count))
        builder.processResponse(Jpake2Response(appInstanceId: 0, centralChallengeHash: pumpRound2))
        pump.readRound2(two.centralChallenge)

        XCTAssertTrue(builder.nextRequest() is Jpake3SessionKeyRequest)
        let pumpNonce = Data(repeating: 0x33, count: 8)
        builder.processResponse(
            Jpake3SessionKeyResponse(appInstanceId: 0, nonce: pumpNonce, reserved: Jpake3SessionKeyResponse.RESERVED)
        )

        let four = try XCTUnwrap(builder.nextRequest() as? Jpake4KeyConfirmationRequest)
        let pumpKey = Hkdf.build(nonce: pumpNonce, keyMaterial: pump.deriveSecret())
        XCTAssertEqual(four.hashDigest == HmacSha256.hmac(four.nonce, key: pumpKey), code == pumpCode)
        let confirmationNonce = Data(repeating: 0x44, count: 8)
        builder.processResponse(
            Jpake4KeyConfirmationResponse(
                appInstanceId: 0,
                nonce: confirmationNonce,
                reserved: Jpake4KeyConfirmationResponse.RESERVED,
                hashDigest: HmacSha256.hmac(confirmationNonce, key: pumpKey)
            )
        )
        XCTAssertNil(builder.nextRequest())
        return builder
    }

    func testBuilderCompletesEveryRoundWithAPumpHoldingItsCode() throws {
        let builder = try pair(code: "123456", pumpCode: "123456")

        XCTAssertTrue(builder.done())
        XCTAssertEqual(builder.getDerivedSecret()?.count, 32)
    }

    func testBuilderIsRejectedAtKeyConfirmationByAPumpHoldingAnotherCode() throws {
        let builder = try pair(code: "123456", pumpCode: "123457")

        XCTAssertFalse(builder.done())
        XCTAssertTrue(builder.rejectedAtKeyConfirmation())
    }
}
