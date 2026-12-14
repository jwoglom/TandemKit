// P-256 on 64-bit limbs, so nothing here depends on the width of Int, which BigInt needs to be 64 bits.
// Not constant-time: how long an operation takes depends on its operands, as it does in BigInt.
enum NativeP256 {
    static let field = Montgomery(
        modulus: UInt256(0xFFFF_FFFF_0000_0001, 0x0000_0000_0000_0000, 0x0000_0000_FFFF_FFFF, 0xFFFF_FFFF_FFFF_FFFF)
    )
    static let order = Montgomery(
        modulus: UInt256(0xFFFF_FFFF_0000_0000, 0xFFFF_FFFF_FFFF_FFFF, 0xBCE6_FAAD_A717_9E84, 0xF3B9_CAC2_FC63_2551)
    )

    struct UInt256: Equatable {
        var limb0: UInt64
        var limb1: UInt64
        var limb2: UInt64
        var limb3: UInt64

        static let zero = UInt256(0, 0, 0, 0)
        static let one = UInt256(0, 0, 0, 1)

        /// Most significant 64 bits first, the order a constant is printed in.
        init(_ limb3: UInt64, _ limb2: UInt64, _ limb1: UInt64, _ limb0: UInt64) {
            self.limb0 = limb0
            self.limb1 = limb1
            self.limb2 = limb2
            self.limb3 = limb3
        }

        init?(bigEndian bytes: [UInt8]) {
            guard bytes.count == 32 else { return nil }
            self = .zero
            for (index, byte) in bytes.enumerated() {
                self[3 - index / 8] |= UInt64(byte) << UInt64(8 * (7 - index % 8))
            }
        }

        /// Limb 0 is the least significant.
        subscript(index: Int) -> UInt64 {
            get {
                switch index {
                case 0: return limb0
                case 1: return limb1
                case 2: return limb2
                default: return limb3
                }
            }
            set {
                switch index {
                case 0: limb0 = newValue
                case 1: limb1 = newValue
                case 2: limb2 = newValue
                default: limb3 = newValue
                }
            }
        }

        var bigEndianBytes: [UInt8] {
            (0 ..< 32).map { UInt8(truncatingIfNeeded: self[3 - $0 / 8] >> UInt64(8 * (7 - $0 % 8))) }
        }

        var isZero: Bool { self == .zero }

        func bit(_ index: Int) -> Bool {
            (self[index / 64] >> UInt64(index % 64)) & 1 == 1
        }

        func adding(_ other: UInt256) -> (sum: UInt256, carry: Bool) {
            var sum = UInt256.zero
            var carry = false
            for index in 0 ..< 4 {
                let (partial, first) = self[index].addingReportingOverflow(other[index])
                let (limb, second) = partial.addingReportingOverflow(carry ? 1 : 0)
                sum[index] = limb
                carry = first || second
            }
            return (sum, carry)
        }

        func subtracting(_ other: UInt256) -> (difference: UInt256, borrow: Bool) {
            var difference = UInt256.zero
            var borrow = false
            for index in 0 ..< 4 {
                let (partial, first) = self[index].subtractingReportingOverflow(other[index])
                let (limb, second) = partial.subtractingReportingOverflow(borrow ? 1 : 0)
                difference[index] = limb
                borrow = first || second
            }
            return (difference, borrow)
        }

        static func < (lhs: UInt256, rhs: UInt256) -> Bool {
            lhs.subtracting(rhs).borrow
        }

        /// Big-endian bytes of any length, reduced a bit at a time; `modulus` may be even.
        static func reducing<Bytes: Sequence>(_ bytes: Bytes, modulo modulus: UInt256) -> UInt256
            where Bytes.Element == UInt8
        {
            var remainder = UInt256.zero
            for byte in bytes {
                for shift in stride(from: UInt8(7), through: 0, by: -1) {
                    let bit = UInt256(0, 0, 0, UInt64((byte >> shift) & 1))
                    let (doubled, overflow) = remainder.adding(remainder)
                    remainder = doubled.adding(bit).sum
                    // The doubled value is under twice the modulus, so one wrapping subtraction lands it.
                    if overflow || !(remainder < modulus) {
                        remainder = remainder.subtracting(modulus).difference
                    }
                }
            }
            return remainder
        }
    }

    /// Arithmetic modulo an odd `modulus` above 2^255, with R = 2^256.
    struct Montgomery {
        let modulus: UInt256
        /// -modulus^-1 mod 2^64.
        let negatedInverse: UInt64
        /// R mod modulus, which is 1 in Montgomery form.
        let one: UInt256
        let rSquared: UInt256

        init(modulus: UInt256) {
            self.modulus = modulus

            // Newton's iteration doubles the correct low bits each round; an odd number is its own inverse mod 8.
            var inverse = modulus[0]
            for _ in 0 ..< 5 {
                inverse = inverse &* (2 &- modulus[0] &* inverse)
            }
            negatedInverse = 0 &- inverse

            let one = UInt256.zero.subtracting(modulus).difference
            var power = one
            for _ in 0 ..< 256 {
                power = Montgomery.add(power, power, modulo: modulus)
            }
            self.one = one
            rSquared = power
        }

        private static func add(_ a: UInt256, _ b: UInt256, modulo modulus: UInt256) -> UInt256 {
            let (sum, carry) = a.adding(b)
            return carry || !(sum < modulus) ? sum.subtracting(modulus).difference : sum
        }

        func add(_ a: UInt256, _ b: UInt256) -> UInt256 {
            Montgomery.add(a, b, modulo: modulus)
        }

        func subtract(_ a: UInt256, _ b: UInt256) -> UInt256 {
            let (difference, borrow) = a.subtracting(b)
            return borrow ? difference.adding(modulus).sum : difference
        }

        /// a·b·R^-1 mod modulus, by coarsely integrated operand scanning.
        func multiply(_ a: UInt256, _ b: UInt256) -> UInt256 {
            var t = UInt256.zero
            var t4: UInt64 = 0
            for i in 0 ..< 4 {
                var carry: UInt64 = 0
                for j in 0 ..< 4 {
                    let product = a[j].multipliedFullWidth(by: b[i])
                    let (partial, first) = t[j].addingReportingOverflow(product.low)
                    let (limb, second) = partial.addingReportingOverflow(carry)
                    t[j] = limb
                    carry = product.high + (first ? 1 : 0) + (second ? 1 : 0)
                }
                let (top, topCarry) = t4.addingReportingOverflow(carry)
                var t5: UInt64 = topCarry ? 1 : 0

                let m = t[0] &* negatedInverse
                var product = m.multipliedFullWidth(by: modulus[0])
                carry = product.high + (t[0].addingReportingOverflow(product.low).overflow ? 1 : 0)
                for j in 1 ..< 4 {
                    product = m.multipliedFullWidth(by: modulus[j])
                    let (partial, first) = t[j].addingReportingOverflow(product.low)
                    let (limb, second) = partial.addingReportingOverflow(carry)
                    t[j - 1] = limb
                    carry = product.high + (first ? 1 : 0) + (second ? 1 : 0)
                }
                let (limb, carried) = top.addingReportingOverflow(carry)
                t[3] = limb
                t5 += carried ? 1 : 0
                t4 = t5
            }
            return t4 != 0 || !(t < modulus) ? t.subtracting(modulus).difference : t
        }

        func toMontgomery(_ a: UInt256) -> UInt256 {
            multiply(a, rSquared)
        }

        func fromMontgomery(_ a: UInt256) -> UInt256 {
            multiply(a, .one)
        }

        /// a^(modulus - 2) in Montgomery form, the inverse for a prime modulus; 0 gives 0.
        func inverse(_ a: UInt256) -> UInt256 {
            let exponent = modulus.subtracting(UInt256(0, 0, 0, 2)).difference
            var result = one
            for index in stride(from: 255, through: 0, by: -1) {
                result = multiply(result, result)
                if exponent.bit(index) {
                    result = multiply(result, a)
                }
            }
            return result
        }
    }

    /// An integer mod p, held in Montgomery form.
    struct FieldElement: Equatable {
        private let montgomery: UInt256

        static let zero = FieldElement(montgomery: .zero)
        static let one = FieldElement(montgomery: field.one)

        private init(montgomery: UInt256) {
            self.montgomery = montgomery
        }

        /// `value` must be below p.
        fileprivate init(_ value: UInt256) {
            montgomery = field.toMontgomery(value)
        }

        /// Nil unless `bytes` is 32 bytes holding a value below p.
        init?(bigEndian bytes: [UInt8]) {
            guard let value = UInt256(bigEndian: bytes), value < field.modulus else { return nil }
            self.init(value)
        }

        var bigEndianBytes: [UInt8] {
            field.fromMontgomery(montgomery).bigEndianBytes
        }

        var isZero: Bool { montgomery.isZero }

        var squared: FieldElement { self * self }

        var inverse: FieldElement {
            FieldElement(montgomery: field.inverse(montgomery))
        }

        static func + (lhs: FieldElement, rhs: FieldElement) -> FieldElement {
            FieldElement(montgomery: field.add(lhs.montgomery, rhs.montgomery))
        }

        static func - (lhs: FieldElement, rhs: FieldElement) -> FieldElement {
            FieldElement(montgomery: field.subtract(lhs.montgomery, rhs.montgomery))
        }

        static func * (lhs: FieldElement, rhs: FieldElement) -> FieldElement {
            FieldElement(montgomery: field.multiply(lhs.montgomery, rhs.montgomery))
        }
    }

    /// An integer mod the group order n, always below n.
    struct Scalar: Equatable {
        private let value: UInt256

        static let zero = Scalar(value: .zero)

        private init(value: UInt256) {
            self.value = value
        }

        /// Big-endian bytes of any length, none included, mod n.
        init<Bytes: Sequence>(reducing bytes: Bytes) where Bytes.Element == UInt8 {
            value = UInt256.reducing(bytes, modulo: order.modulus)
        }

        /// 1 + (bytes mod (n - 1)), which is in 1 ..< n.
        static func privateKey<Bytes: Sequence>(reducing bytes: Bytes) -> Scalar where Bytes.Element == UInt8 {
            let orderMinusOne = order.modulus.subtracting(.one).difference
            return Scalar(value: UInt256.reducing(bytes, modulo: orderMinusOne).adding(.one).sum)
        }

        var isZero: Bool { value.isZero }

        var bigEndianBytes: [UInt8] { value.bigEndianBytes }

        /// Without leading zero bytes, and one zero byte for 0, as BigInt's `asMagnitudeBytes` gives.
        var magnitudeBytes: [UInt8] {
            let bytes = Array(value.bigEndianBytes.drop { $0 == 0 })
            return bytes.isEmpty ? [0] : bytes
        }

        var negated: Scalar { .zero - self }

        func bit(_ index: Int) -> Bool {
            value.bit(index)
        }

        static func + (lhs: Scalar, rhs: Scalar) -> Scalar {
            Scalar(value: order.add(lhs.value, rhs.value))
        }

        static func - (lhs: Scalar, rhs: Scalar) -> Scalar {
            Scalar(value: order.subtract(lhs.value, rhs.value))
        }

        static func * (lhs: Scalar, rhs: Scalar) -> Scalar {
            Scalar(value: order.multiply(order.multiply(lhs.value, rhs.value), order.rSquared))
        }
    }

    enum Point: Equatable {
        case infinity
        case affine(x: FieldElement, y: FieldElement)

        static let generator = Point.affine(
            x: FieldElement(
                UInt256(0x6B17_D1F2_E12C_4247, 0xF8BC_E6E5_63A4_40F2, 0x7703_7D81_2DEB_33A0, 0xF4A1_3945_D898_C296)
            ),
            y: FieldElement(
                UInt256(0x4FE3_42E2_FE1A_7F9B, 0x8EE7_EB4A_7C0F_9E16, 0x2BCE_3357_6B31_5ECE, 0xCBB6_4068_37BF_51F5)
            )
        )

        private static let b = FieldElement(
            UInt256(0x5AC6_35D8_AA3A_93E7, 0xB3EB_BD55_7698_86BC, 0x651D_06B0_CC53_B0F6, 0x3BCE_3C3E_27D2_604B)
        )

        /// An uncompressed SEC 1 point on the curve. Nil for any other encoding, the point at infinity's included.
        init?(sec1 bytes: [UInt8]) {
            guard bytes.count == 65, bytes[0] == 0x04,
                  let x = FieldElement(bigEndian: Array(bytes[1 ..< 33])),
                  let y = FieldElement(bigEndian: Array(bytes[33 ..< 65])),
                  y.squared == x.squared * x - (x + x + x) + Point.b
            else { return nil }
            self = .affine(x: x, y: y)
        }

        /// Uncompressed, or the single zero byte SEC 1 gives the point at infinity.
        var sec1: [UInt8] {
            switch self {
            case .infinity: return [0x00]
            case let .affine(x, y): return [0x04] + x.bigEndianBytes + y.bigEndianBytes
            }
        }

        var negated: Point {
            switch self {
            case .infinity: return .infinity
            case let .affine(x, y): return .affine(x: x, y: .zero - y)
            }
        }

        static func + (lhs: Point, rhs: Point) -> Point {
            Jacobian(lhs).adding(Jacobian(rhs)).affine
        }

        func multiplied(by scalar: Scalar) -> Point {
            let base = Jacobian(self)
            var result = Jacobian.infinity
            for index in stride(from: 255, through: 0, by: -1) {
                result = result.doubled
                if scalar.bit(index) {
                    result = result.adding(base)
                }
            }
            return result.affine
        }
    }

    /// (X, Y, Z) for the affine point (X/Z^2, Y/Z^3); Z = 0 is the point at infinity.
    private struct Jacobian {
        let x: FieldElement
        let y: FieldElement
        let z: FieldElement

        static let infinity = Jacobian(x: .one, y: .one, z: .zero)

        init(x: FieldElement, y: FieldElement, z: FieldElement) {
            self.x = x
            self.y = y
            self.z = z
        }

        init(_ point: Point) {
            switch point {
            case .infinity: self = .infinity
            case let .affine(x, y): self.init(x: x, y: y, z: .one)
            }
        }

        var affine: Point {
            guard !z.isZero else { return .infinity }
            let zInverse = z.inverse
            let zInverseSquared = zInverse.squared
            return .affine(x: x * zInverseSquared, y: y * zInverseSquared * zInverse)
        }

        /// For a curve with a = -3.
        var doubled: Jacobian {
            guard !z.isZero else { return self }
            let delta = z.squared
            let gamma = y.squared
            let beta = x * gamma
            let product = (x - delta) * (x + delta)
            let alpha = product + product + product
            let fourBeta = beta + beta + beta + beta
            let x3 = alpha.squared - fourBeta - fourBeta
            let gammaSquared = gamma.squared
            let fourGammaSquared = gammaSquared + gammaSquared + gammaSquared + gammaSquared
            return Jacobian(
                x: x3,
                y: alpha * (fourBeta - x3) - fourGammaSquared - fourGammaSquared,
                z: (y + z).squared - gamma - delta
            )
        }

        func adding(_ other: Jacobian) -> Jacobian {
            guard !z.isZero else { return other }
            guard !other.z.isZero else { return self }
            let z1Squared = z.squared
            let z2Squared = other.z.squared
            let u1 = x * z2Squared
            let u2 = other.x * z1Squared
            let s1 = y * other.z * z2Squared
            let s2 = other.y * z * z1Squared
            let h = u2 - u1
            let r = s2 - s1
            // The same x: the general formula divides by zero for a point added to itself or to its negative.
            guard !h.isZero else { return r.isZero ? doubled : .infinity }
            let hSquared = h.squared
            let hCubed = h * hSquared
            let v = u1 * hSquared
            let x3 = r.squared - hCubed - v - v
            return Jacobian(x: x3, y: r * (v - x3) - s1 * hCubed, z: z * other.z * h)
        }
    }
}
