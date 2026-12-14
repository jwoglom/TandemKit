import Foundation
@testable import TandemKit
import XCTest
#if canImport(CryptoKit)
    import CryptoKit
#else
    import Crypto
#endif

final class NativeP256Tests: XCTestCase {
    func testKnownAnswerChecksPass() {
        for check in NativeP256KnownAnswers.checks {
            for failure in check.failures() {
                XCTFail("\(check.name): \(failure)")
            }
        }
    }

    func testPublicKeysMatchThePlatformsP256() throws {
        let random = SeededRandom(seed: 0x7075_626C_6963)
        for _ in 0 ..< 64 {
            let scalar = NativeP256.Scalar.privateKey(reducing: random.bytes(32))
            let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(scalar.bigEndianBytes))

            XCTAssertEqual(
                Data(NativeP256.Point.generator.multiplied(by: scalar).sec1),
                key.publicKey.x963Representation,
                NativeP256KnownAnswers.hex(scalar.bigEndianBytes)
            )
        }
    }

    func testSharedSecretsMatchThePlatformsECDH() throws {
        let random = SeededRandom(seed: 0x7368_6172_6564)
        for _ in 0 ..< 64 {
            let scalar = NativeP256.Scalar.privateKey(reducing: random.bytes(32))
            let peerScalar = NativeP256.Scalar.privateKey(reducing: random.bytes(32))
            let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(scalar.bigEndianBytes))
            let peer = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(peerScalar.bigEndianBytes)).publicKey

            let peerPoint = try XCTUnwrap(NativeP256.Point(sec1: [UInt8](peer.x963Representation)))
            let shared = try key.sharedSecretFromKeyAgreement(with: peer).withUnsafeBytes { Data($0) }

            XCTAssertEqual(
                Data(peerPoint.multiplied(by: scalar).sec1[1 ..< 33]),
                shared,
                "\(NativeP256KnownAnswers.hex(scalar.bigEndianBytes)) * \(NativeP256KnownAnswers.hex(peer.x963Representation))"
            )
        }
    }

    #if !canImport(CryptoKit)
        func testSwiftCryptoRefusesWhatTheNativeDecoderRefuses() {
            for row in NativeP256Vectors.refusedPoints {
                XCTAssertThrowsError(
                    try P256.KeyAgreement.PublicKey(x963Representation: Data(NativeP256KnownAnswers.bytes(row[1]))),
                    row[0]
                )
            }
        }
    #endif
}

#if canImport(SwiftECC) && canImport(BigInt) && !os(watchOS)

    final class JpakeCurveAgreementTests: XCTestCase {
        private typealias Handshake = NativeP256KnownAnswers.Transcript

        private func handshake<Client: JpakeCurve, Server: JpakeCurve>(
            _ vector: NativeP256Vectors.Handshake,
            client: Client.Type,
            server: Server.Type
        ) -> Handshake {
            NativeP256KnownAnswers.handshake(
                client: client,
                server: server,
                clientPassword: Data(vector.clientPassword.utf8),
                serverPassword: Data(vector.serverPassword.utf8),
                clientSeed: vector.clientSeed,
                serverSeed: vector.serverSeed
            )
        }

        func testSwiftECCWritesTheReferenceTranscripts() {
            for (index, vector) in NativeP256Vectors.handshakes.enumerated() {
                let transcript = handshake(vector, client: SwiftECCJpakeCurve.self, server: SwiftECCJpakeCurve.self)

                XCTAssertEqual(transcript.clientRound1.hexadecimalString, vector.clientRound1, "handshake \(index)")
                XCTAssertEqual(transcript.serverRound1.hexadecimalString, vector.serverRound1, "handshake \(index)")
                XCTAssertEqual(transcript.clientRound2.hexadecimalString, vector.clientRound2, "handshake \(index)")
                XCTAssertEqual(transcript.serverRound2.hexadecimalString, vector.serverRound2, "handshake \(index)")
                XCTAssertEqual(transcript.clientSecret.hexadecimalString, vector.clientSecret, "handshake \(index)")
                XCTAssertEqual(transcript.serverSecret.hexadecimalString, vector.serverSecret, "handshake \(index)")
            }
        }

        // A SwiftECC handshake takes seconds in a debug build, so only a few seeds beyond the reference's.
        func testBothCurvesWriteTheSameBytesForTheSameRandomBytes() {
            for seed in UInt64(0) ..< 3 {
                let vector = NativeP256Vectors.Handshake(
                    clientPassword: "123456",
                    serverPassword: seed == 2 ? "654321" : "123456",
                    clientSeed: seed,
                    serverSeed: seed ^ 0xFFFF_0000_FFFF_0000,
                    clientRound1: "",
                    serverRound1: "",
                    clientRound2: "",
                    serverRound2: "",
                    clientSecret: "",
                    serverSecret: ""
                )

                XCTAssertEqual(
                    handshake(vector, client: SwiftECCJpakeCurve.self, server: SwiftECCJpakeCurve.self),
                    handshake(vector, client: NativeJpakeCurve.self, server: NativeJpakeCurve.self),
                    "seed \(seed)"
                )
            }
        }
    }

#endif
