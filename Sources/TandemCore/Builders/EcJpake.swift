import Foundation

#if canImport(SwiftECC) && canImport(BigInt) && !os(watchOS)
    typealias EcJpake = EcJpakeSession<SwiftECCJpakeCurve>
#else
    typealias EcJpake = EcJpakeSession<NativeJpakeCurve>
#endif

final class EcJpakeSession<Curve: JpakeCurve> {
    enum Role {
        case client
        case server
    }

    typealias RandomBytesGenerator = (Int) -> Data

    private var xm1: Curve.Scalar?
    private var Xm1: Curve.Point?
    private var xm2: Curve.Scalar?
    private var Xm2: Curve.Point?
    private var Xp1: Curve.Point?
    private var Xp2: Curve.Point?
    private var Xp: Curve.Point?
    private var s: Curve.Scalar

    private var hasPeerRound1 = false
    private var hasPeerRound2 = false
    private var myRound1: Data?
    private var myRound2: Data?
    private var derivedSecret: Data?

    let role: Role
    let myId: Data
    let peerId: Data
    let rand: RandomBytesGenerator
    let curve: Curve

    init(role: Role, password: Data, random: @escaping RandomBytesGenerator) {
        self.role = role
        rand = random
        curve = Curve()
        s = curve.scalar(magnitude: password)

        if role == .client {
            myId = Data("client".utf8)
            peerId = Data("server".utf8)
        } else {
            myId = Data("server".utf8)
            peerId = Data("client".utf8)
        }
    }

    func getRound1() -> Data {
        if let data = myRound1 {
            return data
        }

        var out = Data()
        let kp1 = genKeyPair(curve.generator)
        xm1 = kp1.priv
        Xm1 = kp1.pub

        writePoint(Xm1!, to: &out)
        writeZkp(&out, base: curve.generator, x: xm1!, X: Xm1!, id: myId)

        let kp2 = genKeyPair(curve.generator)
        xm2 = kp2.priv
        Xm2 = kp2.pub

        writePoint(Xm2!, to: &out)
        writeZkp(&out, base: curve.generator, x: xm2!, X: Xm2!, id: myId)

        myRound1 = out
        return out
    }

    func readRound1(_ data: Data) {
        precondition(!hasPeerRound1, "Invalid protocol state")
        var r = DataReader(data)
        Xp1 = readPoint(&r)
        readZkp(&r, base: curve.generator, X: Xp1!, id: peerId)
        Xp2 = readPoint(&r)
        readZkp(&r, base: curve.generator, X: Xp2!, id: peerId)
        hasPeerRound1 = true
    }

    func getRound2() -> Data {
        if let data = myRound2 { return data }
        precondition(hasPeerRound1 && myRound1 != nil, "Invalid protocol state")
        var out = Data()
        let G = curve.add(curve.add(Xp1!, Xp2!), Xm1!)
        let xm = mulSecret(xm2!, s, negate: false)
        let Xm = curve.multiply(G, by: xm)
        if role == .server {
            writeCurveId(to: &out)
        }
        writePoint(Xm, to: &out)
        writeZkp(&out, base: G, x: xm, X: Xm, id: myId)
        myRound2 = out
        return out
    }

    func readRound2(_ data: Data) {
        precondition(!hasPeerRound2 && hasPeerRound1 && myRound1 != nil, "Invalid protocol state")
        var r = DataReader(data)
        if role == .client {
            readCurveId(&r)
        }
        let G = curve.add(curve.add(Xm1!, Xm2!), Xp1!)
        Xp = readPoint(&r)
        readZkp(&r, base: G, X: Xp!, id: peerId)
        hasPeerRound2 = true
    }

    func deriveSecret() -> Data {
        if let d = derivedSecret { return d }
        precondition(hasPeerRound2, "Invalid protocol state")
        let xm2s = mulSecret(xm2!, s, negate: true)
        let tmp = curve.multiply(Xp2!, by: xm2s)
        let K = curve.multiply(curve.add(Xp!, tmp), by: xm2!)
        let xCoord = Data(curve.encode(K).dropFirst(1).prefix(32))
        derivedSecret = SHA256.hash(xCoord)
        return derivedSecret!
    }

    // MARK: - ZKP helpers

    private func readZkp(_ reader: inout DataReader, base: Curve.Point, X: Curve.Point, id: Data) {
        let V = readPoint(&reader)
        let r = readNum(&reader)
        let h = zkpHash(base: base, V: V, X: X, id: id)
        let lhs = curve.add(curve.multiply(base, by: r), curve.multiply(X, by: h))
        precondition(lhs == V, "Validation failed")
    }

    private func writeZkp(_ out: inout Data, base: Curve.Point, x: Curve.Scalar, X: Curve.Point, id: Data) {
        let kp = genKeyPair(base)
        let v = kp.priv
        let V = kp.pub

        let h = zkpHash(base: base, V: V, X: X, id: id)
        let r = curve.subtract(v, curve.multiply(x, h))

        writePoint(V, to: &out)
        writeNum(r, to: &out)
    }

    private func zkpHash(base: Curve.Point, V: Curve.Point, X: Curve.Point, id: Data) -> Curve.Scalar {
        var out = Data()
        writeZkpHashPoint(base, to: &out)
        writeZkpHashPoint(V, to: &out)
        writeZkpHashPoint(X, to: &out)
        out.appendUInt32BE(UInt32(id.count))
        out.append(id)

        return curve.scalar(magnitude: SHA256.hash(out))
    }

    private func writeZkpHashPoint(_ point: Curve.Point, to out: inout Data) {
        let enc = curve.encode(point)
        out.appendUInt32BE(UInt32(enc.count))
        out.append(contentsOf: enc)
    }

    // MARK: - Encoding helpers

    private func writePoint(_ p: Curve.Point, to out: inout Data) {
        let enc = curve.encode(p)
        precondition(enc.count < 256, "Encoded point too long")
        out.appendUInt8(UInt8(enc.count))
        out.append(contentsOf: enc)
    }

    private func readPoint(_ reader: inout DataReader) -> Curve.Point {
        let len = Int(reader.readUInt8())
        guard let point = curve.decode([UInt8](reader.read(len))) else {
            preconditionFailure("Invalid point")
        }
        return point
    }

    private func writeNum(_ n: Curve.Scalar, to out: inout Data) {
        let enc = curve.magnitudeBytes(n)
        precondition(enc.count < 256, "Integer too long")
        out.appendUInt8(UInt8(enc.count))
        out.append(contentsOf: enc)
    }

    private func readNum(_ reader: inout DataReader) -> Curve.Scalar {
        let len = Int(reader.readUInt8())
        return curve.scalar(magnitude: reader.read(len))
    }

    private func writeCurveId(to out: inout Data) {
        out.appendUInt8(3)
        out.appendUInt16BE(23)
    }

    private func readCurveId(_ reader: inout DataReader) {
        let type = reader.readUInt8()
        precondition(type == 3, "Invalid message")
        let id = reader.readUInt16BE()
        precondition(id == 23, "Unexpected curve type")
    }

    // MARK: - Math helpers

    private func genKeyPair(_ G: Curve.Point) -> (priv: Curve.Scalar, pub: Curve.Point) {
        let priv = curve.privateKey(magnitude: rand(32))
        return (priv, curve.multiply(G, by: priv))
    }

    private func mulSecret(_ X: Curve.Scalar, _ S: Curve.Scalar, negate: Bool) -> Curve.Scalar {
        let R = curve.multiply(X, curve.blind(S, with: rand(16)))
        return negate ? curve.negate(R) : R
    }
}

// MARK: - Byte helpers

private struct DataReader {
    private let data: Data
    private var idx: Int

    init(_ data: Data) {
        self.data = data
        idx = data.startIndex
    }

    mutating func read(_ count: Int) -> Data {
        let end = idx + count
        let sub = data[idx ..< end]
        idx = end
        return sub
    }

    mutating func readUInt8() -> UInt8 {
        let v = data[idx]
        idx += 1
        return v
    }

    mutating func readUInt16BE() -> UInt16 {
        let bytes = read(2)
        return UInt16(bytes[bytes.startIndex]) << 8 | UInt16(bytes[bytes.startIndex + 1])
    }
}

private extension Data {
    mutating func appendUInt8(_ v: UInt8) { append(contentsOf: [v]) }
    mutating func appendUInt16BE(_ v: UInt16) {
        var be = v.bigEndian
        Swift.withUnsafeBytes(of: &be) { append(contentsOf: $0) }
    }

    mutating func appendUInt32BE(_ v: UInt32) {
        var be = v.bigEndian
        Swift.withUnsafeBytes(of: &be) { append(contentsOf: $0) }
    }
}
