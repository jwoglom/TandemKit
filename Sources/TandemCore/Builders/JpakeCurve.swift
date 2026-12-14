import Foundation

/// The P-256 arithmetic `EcJpakeSession` runs on. A scalar is an integer mod the group order.
protocol JpakeCurve {
    associatedtype Scalar
    associatedtype Point: Equatable

    init()

    var generator: Point { get }

    /// Big-endian bytes of any length.
    func scalar(magnitude: Data) -> Scalar
    /// 1 + (magnitude mod (order - 1)).
    func privateKey(magnitude: Data) -> Scalar
    /// `scalar` plus `magnitude` times the group order, which changes no product mod the order.
    func blind(_ scalar: Scalar, with magnitude: Data) -> Scalar
    func multiply(_ a: Scalar, _ b: Scalar) -> Scalar
    func subtract(_ a: Scalar, _ b: Scalar) -> Scalar
    func negate(_ scalar: Scalar) -> Scalar
    /// Big-endian without leading zero bytes, and one zero byte for 0.
    func magnitudeBytes(_ scalar: Scalar) -> [UInt8]

    func add(_ p: Point, _ q: Point) -> Point
    func multiply(_ point: Point, by scalar: Scalar) -> Point
    /// SEC 1, uncompressed.
    func encode(_ point: Point) -> [UInt8]
    func decode(_ bytes: [UInt8]) -> Point?
}

struct NativeJpakeCurve: JpakeCurve {
    var generator: NativeP256.Point { .generator }

    func scalar(magnitude: Data) -> NativeP256.Scalar {
        NativeP256.Scalar(reducing: magnitude)
    }

    func privateKey(magnitude: Data) -> NativeP256.Scalar {
        .privateKey(reducing: magnitude)
    }

    // A scalar here is already reduced, so the multiple of the order would be reduced away again.
    func blind(_ scalar: NativeP256.Scalar, with _: Data) -> NativeP256.Scalar {
        scalar
    }

    func multiply(_ a: NativeP256.Scalar, _ b: NativeP256.Scalar) -> NativeP256.Scalar {
        a * b
    }

    func subtract(_ a: NativeP256.Scalar, _ b: NativeP256.Scalar) -> NativeP256.Scalar {
        a - b
    }

    func negate(_ scalar: NativeP256.Scalar) -> NativeP256.Scalar {
        scalar.negated
    }

    func magnitudeBytes(_ scalar: NativeP256.Scalar) -> [UInt8] {
        scalar.magnitudeBytes
    }

    func add(_ p: NativeP256.Point, _ q: NativeP256.Point) -> NativeP256.Point {
        p + q
    }

    func multiply(_ point: NativeP256.Point, by scalar: NativeP256.Scalar) -> NativeP256.Point {
        point.multiplied(by: scalar)
    }

    func encode(_ point: NativeP256.Point) -> [UInt8] {
        point.sec1
    }

    func decode(_ bytes: [UInt8]) -> NativeP256.Point? {
        NativeP256.Point(sec1: bytes)
    }
}
