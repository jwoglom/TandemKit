// BigInt does not compile where Int is 32 bits (watchOS arm64_32), and neither library compiles on Linux.
#if canImport(SwiftECC) && canImport(BigInt) && !os(watchOS)
    import BigInt
    import Foundation
    import SwiftECC

    struct SwiftECCJpakeCurve: JpakeCurve {
        typealias Scalar = BInt
        typealias Point = SwiftECC.Point

        let domain = Domain.instance(curve: .EC256r1)

        var generator: Point { domain.g }

        func scalar(magnitude: Data) -> BInt {
            BInt(magnitude: [UInt8](magnitude)).mod(domain.order)
        }

        func privateKey(magnitude: Data) -> BInt {
            BInt(magnitude: [UInt8](magnitude)) % (domain.order - 1) + 1
        }

        func blind(_ scalar: BInt, with magnitude: Data) -> BInt {
            BInt(magnitude: [UInt8](magnitude)) * domain.order + scalar
        }

        func multiply(_ a: BInt, _ b: BInt) -> BInt {
            (a * b).mod(domain.order)
        }

        func subtract(_ a: BInt, _ b: BInt) -> BInt {
            (a - b).mod(domain.order)
        }

        func negate(_ scalar: BInt) -> BInt {
            (-scalar).mod(domain.order)
        }

        func magnitudeBytes(_ scalar: BInt) -> [UInt8] {
            scalar.asMagnitudeBytes()
        }

        func add(_ p: Point, _ q: Point) -> Point {
            try! domain.addPoints(p, q)
        }

        func multiply(_ point: Point, by scalar: BInt) -> Point {
            try! domain.multiplyPoint(point, scalar)
        }

        func encode(_ point: Point) -> [UInt8] {
            try! domain.encodePoint(point)
        }

        // Also takes a compressed point and the point at infinity's single zero byte, which the native curve refuses.
        func decode(_ bytes: [UInt8]) -> Point? {
            try? domain.decodePoint(bytes)
        }
    }
#endif
