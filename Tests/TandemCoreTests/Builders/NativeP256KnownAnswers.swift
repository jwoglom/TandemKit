import Foundation
#if canImport(TandemKit)
    @testable import TandemKit
#endif

// JpakeMathCheck compiles this file too and runs it where Int is 32 bits, so nothing here uses XCTest.

struct KnownAnswerCheck {
    let name: String
    /// Empty when the check passes.
    let failures: () -> [String]
}

/// SplitMix64. Each call draws whole 64-bit words, big-endian, and drops what it does not use, as
/// `scripts/jpake-reference-vectors.py` does.
final class SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    func bytes(_ count: Int) -> Data {
        var out = Data()
        while out.count < count {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            out.append(contentsOf: (0 ..< 8).map { UInt8(truncatingIfNeeded: z >> UInt64(56 - 8 * $0)) })
        }
        return out.prefix(count)
    }

    func scalar() -> NativeP256.Scalar {
        NativeP256.Scalar(reducing: bytes(32))
    }
}

enum NativeP256KnownAnswers {
    typealias Scalar = NativeP256.Scalar
    typealias Point = NativeP256.Point
    typealias FieldElement = NativeP256.FieldElement

    static let checks = [
        KnownAnswerCheck(name: "field arithmetic mod p", failures: fieldArithmetic),
        KnownAnswerCheck(name: "scalar arithmetic mod the group order", failures: scalarArithmetic),
        KnownAnswerCheck(name: "scalars reduced from bytes of any length", failures: scalarReduction),
        KnownAnswerCheck(name: "private keys drawn as 1 + (bytes mod (order - 1))", failures: privateKeys),
        KnownAnswerCheck(name: "multiples of the generator", failures: generatorMultiples),
        KnownAnswerCheck(name: "multiples and sums of other points", failures: pointArithmetic),
        KnownAnswerCheck(name: "group identities", failures: groupIdentities),
        KnownAnswerCheck(name: "point encoding, and the encodings refused", failures: pointEncoding),
        KnownAnswerCheck(name: "JPAKE transcripts of the reference", failures: handshakeTranscripts),
        KnownAnswerCheck(name: "JPAKE between two parties", failures: twoPartyHandshakes)
    ]

    // MARK: - Checks

    static func fieldArithmetic() -> [String] {
        var failures: [String] = []
        for row in NativeP256Vectors.field {
            guard let a = FieldElement(bigEndian: bytes(row[0])), let b = FieldElement(bigEndian: bytes(row[1])) else {
                failures.append("\(row[0]) or \(row[1]) was refused as a field element")
                continue
            }
            let answers = [
                (a + b, row[2], "\(row[0]) + \(row[1])"),
                (a - b, row[3], "\(row[0]) - \(row[1])"),
                (a * b, row[4], "\(row[0]) * \(row[1])"),
                (b * a, row[4], "\(row[1]) * \(row[0])"),
                (a.inverse, row[5], "inverse of \(row[0])"),
                (a, row[0], "round trip of \(row[0])")
            ]
            for (element, expected, what) in answers {
                expect(element.bigEndianBytes, expected, what, &failures)
                // Point addition compares field elements, so an unreduced one is wrong whatever its bytes say.
                if element != FieldElement(bigEndian: bytes(expected)) {
                    failures.append("\(what) is \(expected) held unreduced")
                }
            }
        }

        let p = NativeP256.field.modulus.bigEndianBytes
        if FieldElement(bigEndian: p) != nil { failures.append("p was taken as a field element") }
        if FieldElement(bigEndian: [UInt8](repeating: 0xFF, count: 32)) != nil {
            failures.append("2^256 - 1 was taken as a field element")
        }
        if FieldElement(bigEndian: Array(p.dropLast())) != nil { failures.append("31 bytes were taken as a field element") }
        return failures
    }

    static func scalarArithmetic() -> [String] {
        var failures: [String] = []
        let order = NativeP256.order
        for row in NativeP256Vectors.scalars {
            let a = Scalar(reducing: bytes(row[0]))
            let b = Scalar(reducing: bytes(row[1]))
            expect((a + b).bigEndianBytes, row[2], "\(row[0]) + \(row[1])", &failures)
            expect((a - b).bigEndianBytes, row[3], "\(row[0]) - \(row[1])", &failures)
            expect((a * b).bigEndianBytes, row[4], "\(row[0]) * \(row[1])", &failures)
            expect((b * a).bigEndianBytes, row[4], "\(row[1]) * \(row[0])", &failures)
            expect((a + b.negated).bigEndianBytes, row[3], "\(row[0]) + -\(row[1])", &failures)
            if !(a + a.negated).isZero { failures.append("\(row[0]) + its negative is not 0") }

            if let value = NativeP256.UInt256(bigEndian: bytes(row[0])) {
                let inverse = order.fromMontgomery(order.inverse(order.toMontgomery(value)))
                expect(inverse.bigEndianBytes, row[5], "inverse of \(row[0])", &failures)
            }
        }
        return failures
    }

    static func scalarReduction() -> [String] {
        var failures: [String] = []
        for row in NativeP256Vectors.reductions {
            let scalar = Scalar(reducing: bytes(row[0]))
            expect(scalar.bigEndianBytes, row[1], "\"\(row[0])\" mod the order", &failures)
            expect(Scalar(reducing: Data(bytes(row[0]))).bigEndianBytes, row[1], "Data \"\(row[0])\" mod the order", &failures)

            let trimmed = Array(bytes(row[1]).drop { $0 == 0 })
            if scalar.magnitudeBytes != (trimmed.isEmpty ? [0] : trimmed) {
                failures.append("magnitude bytes of \(row[1]) are \(hex(scalar.magnitudeBytes))")
            }
        }
        return failures
    }

    static func privateKeys() -> [String] {
        var failures: [String] = []
        for row in NativeP256Vectors.privateKeys {
            expect(Scalar.privateKey(reducing: bytes(row[0])).bigEndianBytes, row[1], "private key from \"\(row[0])\"", &failures)
        }
        return failures
    }

    static func generatorMultiples() -> [String] {
        var failures: [String] = []
        for row in NativeP256Vectors.generatorMultiples {
            expect(Point.generator.multiplied(by: Scalar(reducing: bytes(row[0]))).sec1, row[1], "\(row[0]) * G", &failures)
        }
        return failures
    }

    static func pointArithmetic() -> [String] {
        var failures: [String] = []
        for row in NativeP256Vectors.pointMultiples {
            guard let point = Point(sec1: bytes(row[1])) else {
                failures.append("\(row[1]) was refused")
                continue
            }
            expect(point.multiplied(by: Scalar(reducing: bytes(row[0]))).sec1, row[2], "\(row[0]) * \(row[1])", &failures)
        }
        for row in NativeP256Vectors.pointSums {
            guard let p = Point(sec1: bytes(row[0])), let q = Point(sec1: bytes(row[1])) else {
                failures.append("\(row[0]) or \(row[1]) was refused")
                continue
            }
            expect((p + q).sec1, row[2], "\(row[0]) + \(row[1])", &failures)
            expect((q + p).sec1, row[2], "\(row[1]) + \(row[0])", &failures)
        }
        return failures
    }

    static func groupIdentities() -> [String] {
        var failures: [String] = []
        func require(_ holds: Bool, _ what: String) {
            if !holds { failures.append(what) }
        }

        let g = Point.generator
        let orderMinusOne = Scalar(reducing: [0]) - Scalar(reducing: [1])
        require(g.multiplied(by: .zero) == .infinity, "0 * G is not the point at infinity")
        require(g.multiplied(by: Scalar(reducing: NativeP256.order.modulus.bigEndianBytes)) == .infinity, "n * G is not the point at infinity")
        require(g.multiplied(by: orderMinusOne) == g.negated, "(n - 1) * G is not -G")
        require(g.multiplied(by: orderMinusOne) + g == .infinity, "(n - 1) * G + G is not the point at infinity")
        require(g + g.negated == .infinity, "G + -G is not the point at infinity")
        require(g + g == g.multiplied(by: Scalar(reducing: [2])), "G + G is not 2 * G")
        require(g + Point.infinity == g && Point.infinity + g == g, "the point at infinity is not the identity")
        require(Point.infinity + .infinity == .infinity, "infinity + infinity is not infinity")
        require(Point.infinity.multiplied(by: orderMinusOne) == .infinity, "a multiple of infinity is not infinity")
        require(Point.infinity.negated == .infinity, "-infinity is not infinity")

        let random = SeededRandom(seed: 0x6964_656E_7469_7479)
        for _ in 0 ..< 4 {
            let a = random.scalar()
            let b = random.scalar()
            let c = random.scalar()
            let aG = g.multiplied(by: a)
            let bG = g.multiplied(by: b)
            let cG = g.multiplied(by: c)
            let names = "a = \(hex(a.bigEndianBytes)), b = \(hex(b.bigEndianBytes)), c = \(hex(c.bigEndianBytes))"
            require(g.multiplied(by: a + b) == aG + bG, "(a + b) * G is not a * G + b * G for \(names)")
            require(g.multiplied(by: a - b) == aG + bG.negated, "(a - b) * G is not a * G - b * G for \(names)")
            require(g.multiplied(by: a * b) == bG.multiplied(by: a), "(a * b) * G is not a * (b * G) for \(names)")
            require(aG.multiplied(by: b) == bG.multiplied(by: a), "b * (a * G) is not a * (b * G) for \(names)")
            require((aG + bG) + cG == aG + (bG + cG), "addition is not associative for \(names)")
            require(aG + aG == aG.multiplied(by: Scalar(reducing: [2])), "P + P is not 2 * P for \(names)")
            require(aG + aG.negated == .infinity, "P + -P is not the point at infinity for \(names)")
            require(aG.multiplied(by: orderMinusOne) == aG.negated, "(n - 1) * P is not -P for \(names)")
        }
        return failures
    }

    static func pointEncoding() -> [String] {
        var failures: [String] = []
        let valid = NativeP256Vectors.generatorMultiples.map { $0[1] } + [NativeP256Vectors.smallPoint]
        for encoding in valid {
            guard let point = Point(sec1: bytes(encoding)) else {
                failures.append("\(encoding) was refused")
                continue
            }
            expect(point.sec1, encoding, "round trip of \(encoding)", &failures)
        }
        for row in NativeP256Vectors.refusedPoints where Point(sec1: bytes(row[1])) != nil {
            failures.append("\(row[0]) was taken as a point: \"\(row[1])\"")
        }
        expect(Point.infinity.sec1, "00", "the point at infinity", &failures)
        return failures
    }

    static func handshakeTranscripts() -> [String] {
        var failures: [String] = []
        for (index, vector) in NativeP256Vectors.handshakes.enumerated() {
            let transcript = handshake(
                clientPassword: Data(vector.clientPassword.utf8),
                serverPassword: Data(vector.serverPassword.utf8),
                clientSeed: vector.clientSeed,
                serverSeed: vector.serverSeed
            )
            expect([UInt8](transcript.clientRound1), vector.clientRound1, "handshake \(index) client round 1", &failures)
            expect([UInt8](transcript.serverRound1), vector.serverRound1, "handshake \(index) server round 1", &failures)
            expect([UInt8](transcript.clientRound2), vector.clientRound2, "handshake \(index) client round 2", &failures)
            expect([UInt8](transcript.serverRound2), vector.serverRound2, "handshake \(index) server round 2", &failures)
            expect([UInt8](transcript.clientSecret), vector.clientSecret, "handshake \(index) client secret", &failures)
            expect([UInt8](transcript.serverSecret), vector.serverSecret, "handshake \(index) server secret", &failures)
        }
        return failures
    }

    static func twoPartyHandshakes() -> [String] {
        var failures: [String] = []
        for seed in UInt64(100) ..< 103 {
            let matching = handshake(
                clientPassword: Data("123456".utf8),
                serverPassword: Data("123456".utf8),
                clientSeed: seed,
                serverSeed: ~seed
            )
            if matching.clientSecret != matching.serverSecret || matching.clientSecret.count != 32 {
                failures.append("seed \(seed): one pairing code gave \(hex(matching.clientSecret)) and \(hex(matching.serverSecret))")
            }

            let differing = handshake(
                clientPassword: Data("123456".utf8),
                serverPassword: Data("123457".utf8),
                clientSeed: seed,
                serverSeed: ~seed
            )
            if differing.clientSecret == differing.serverSecret {
                failures.append("seed \(seed): two pairing codes gave one secret, \(hex(differing.clientSecret))")
            }
        }
        return failures
    }

    // MARK: - Helpers

    struct Transcript: Equatable {
        let clientRound1: Data
        let serverRound1: Data
        let clientRound2: Data
        let serverRound2: Data
        let clientSecret: Data
        let serverSecret: Data
    }

    static func handshake<Client: JpakeCurve, Server: JpakeCurve>(
        client _: Client.Type = NativeJpakeCurve.self,
        server _: Server.Type = NativeJpakeCurve.self,
        clientPassword: Data,
        serverPassword: Data,
        clientSeed: UInt64,
        serverSeed: UInt64
    ) -> Transcript {
        let client = EcJpakeSession<Client>(
            role: .client,
            password: clientPassword,
            random: SeededRandom(seed: clientSeed).bytes
        )
        let server = EcJpakeSession<Server>(
            role: .server,
            password: serverPassword,
            random: SeededRandom(seed: serverSeed).bytes
        )

        let clientRound1 = client.getRound1()
        let serverRound1 = server.getRound1()
        client.readRound1(serverRound1)
        server.readRound1(clientRound1)

        let clientRound2 = client.getRound2()
        let serverRound2 = server.getRound2()
        client.readRound2(serverRound2)
        server.readRound2(clientRound2)

        return Transcript(
            clientRound1: clientRound1,
            serverRound1: serverRound1,
            clientRound2: clientRound2,
            serverRound2: serverRound2,
            clientSecret: client.deriveSecret(),
            serverSecret: server.deriveSecret()
        )
    }

    static func bytes(_ hexadecimal: String) -> [UInt8] {
        var out: [UInt8] = []
        var high: UInt8?
        for digit in hexadecimal.utf8 {
            let value = digit < 0x3A ? digit - 0x30 : (digit | 0x20) - 0x57
            if let first = high {
                out.append(first << 4 | value)
                high = nil
            } else {
                high = value
            }
        }
        return out
    }

    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        let digits = Array("0123456789abcdef".utf8)
        return String(decoding: bytes.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 0x0F)]] }, as: UTF8.self)
    }

    private static func expect(_ actual: [UInt8], _ expected: String, _ what: String, _ failures: inout [String]) {
        if hex(actual) != expected {
            failures.append("\(what) is \(hex(actual)), not \(expected)")
        }
    }
}
