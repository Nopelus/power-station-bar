/// ECDH on secp160r1. System libraries have no 160-bit curves, and the stations speak only this one.
/// Affine and not constant-time, which is acceptable for keys that live for one connection.
enum Secp160r1 {
    struct KeyPair {
        let privateKey: Bytes
        /// x and y, 20 big-endian bytes each.
        let publicKey: Bytes

        /// A random pair.
        init() {
            while true {
                // The group order is above 2^160, so any 20 bytes except zero are a valid key.
                let candidate = (0..<20).map { _ in UInt8.random(in: .min ... .max) }
                if let pair = KeyPair(privateKey: candidate) { self = pair; return }
            }
        }

        init?(privateKey: Bytes) {
            guard let point = multiply(generator, by: privateKey) else { return nil }
            self.privateKey = privateKey
            publicKey = point.x.bytes + point.y.bytes
        }

        /// The x coordinate of the shared point, or nil when `peer` is not a point on the curve.
        func sharedSecret(with peer: Bytes) -> Bytes? {
            guard peer.count == 40 else { return nil }
            let point = Point(x: FieldElement(peer[..<20]), y: FieldElement(peer[20...]))
            guard isOnCurve(point) else { return nil }
            return multiply(point, by: privateKey)?.x.bytes
        }
    }

    struct Point { let x, y: FieldElement }

    static let generator = Point(
        x: FieldElement(high: 0x4A96_B568, middle: 0x8EF5_7328_4664_6989, low: 0x68C3_8BB9_13CB_FC82),
        y: FieldElement(high: 0x23A6_2855, middle: 0x3168_947D_59DC_C912, low: 0x0423_5137_7AC5_FB32))

    // y² = x³ + ax + b
    private static let a = .zero - FieldElement(3)
    private static let b = FieldElement(
        high: 0x1C97_BEFC, middle: 0x54BD_7A8B_65AC_F89F, low: 0x81D4_D4AD_C565_FA45)

    static func isOnCurve(_ point: Point) -> Bool {
        let (x, y) = (point.x, point.y)
        return x < .modulus && y < .modulus && y * y == x * x * x + a * x + b
    }

    /// Double and add. nil stands for the point at infinity.
    private static func multiply(_ point: Point, by scalar: Bytes) -> Point? {
        var result: Point?
        for byte in scalar {
            for bit in (0..<8).reversed() {
                result = add(result, result)
                if byte >> bit & 1 == 1 { result = add(result, point) }
            }
        }
        return result
    }

    private static func add(_ p: Point?, _ q: Point?) -> Point? {
        guard let p else { return q }
        guard let q else { return p }
        let slope: FieldElement
        if p.x == q.x {
            guard p.y == q.y, p.y != .zero else { return nil }
            let square = p.x * p.x
            slope = (square + square + square + a) * (p.y + p.y).inverse
        } else {
            slope = (q.y - p.y) * (q.x - p.x).inverse
        }
        let x = slope * slope - p.x - q.x
        return Point(x: x, y: slope * (p.x - x) - p.y)
    }
}

/// An integer modulo p = 2^160 - 2^31 - 1.
struct FieldElement: Equatable {
    /// `high` holds the top 32 bits; the spare room takes the carry of an addition.
    private let high, middle, low: UInt64

    static let zero = FieldElement(0)
    static let modulus = FieldElement(
        high: 0xFFFF_FFFF, middle: 0xFFFF_FFFF_FFFF_FFFF, low: 0xFFFF_FFFF_7FFF_FFFF)

    init(high: UInt64, middle: UInt64, low: UInt64) {
        (self.high, self.middle, self.low) = (high, middle, low)
    }

    init(_ small: UInt64) { self.init(high: 0, middle: 0, low: small) }

    /// 20 big-endian bytes.
    init(_ bytes: ArraySlice<UInt8>) {
        func integer(_ part: ArraySlice<UInt8>) -> UInt64 { part.reduce(0) { $0 << 8 | UInt64($1) } }
        self.init(high: integer(bytes.prefix(4)), middle: integer(bytes.dropFirst(4).prefix(8)),
                  low: integer(bytes.dropFirst(12)))
    }

    var bytes: Bytes {
        func bigEndian(_ value: UInt64, count: Int) -> Bytes {
            (0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        }
        return bigEndian(high, count: 4) + bigEndian(middle, count: 8) + bigEndian(low, count: 8)
    }

    static func < (x: Self, y: Self) -> Bool {
        (x.high, x.middle, x.low) < (y.high, y.middle, y.low)
    }

    static func + (x: Self, y: Self) -> Self {
        let sum = x.addingWithoutReduction(y)
        return sum < modulus ? sum : sum.subtractingWithoutReduction(modulus)
    }

    static func - (x: Self, y: Self) -> Self {
        (x < y ? x.addingWithoutReduction(modulus) : x).subtractingWithoutReduction(y)
    }

    static func * (x: Self, y: Self) -> Self {
        let digits = [y.high, y.middle >> 32, y.middle & 0xFFFF_FFFF, y.low >> 32, y.low & 0xFFFF_FFFF]
        return digits.reduce(zero) { $0.scaled(by: 1 << 32) + x.scaled(by: $1) }
    }

    /// - Parameter factor: at most 2^32, so that the product fits in three limbs.
    private func scaled(by factor: UInt64) -> Self {
        let lowProduct = low.multipliedFullWidth(by: factor)
        let middleProduct = middle.multipliedFullWidth(by: factor)
        let (middle, carry) = middleProduct.low.addingReportingOverflow(lowProduct.high)
        let high = high * factor + middleProduct.high + (carry ? 1 : 0)
        // 2^160 = 2^31 + 1 modulo p, which folds everything above 160 bits back in.
        return Self(high: high & 0xFFFF_FFFF, middle: middle, low: lowProduct.low)
            + Self((high >> 32) * 0x8000_0001)
    }

    /// x^(p-2), by Fermat's little theorem.
    var inverse: Self {
        let exponent = Self.modulus.subtractingWithoutReduction(FieldElement(2))
        var result = FieldElement(1)
        for index in (0..<160).reversed() {
            result = result * result
            if exponent.bit(index) { result = result * self }
        }
        return result
    }

    private func bit(_ index: Int) -> Bool {
        let limb = index < 64 ? low : index < 128 ? middle : high
        return limb >> (index % 64) & 1 == 1
    }

    private func addingWithoutReduction(_ other: Self) -> Self {
        let (low, lowCarry) = low.addingReportingOverflow(other.low)
        let (partial, partialCarry) = middle.addingReportingOverflow(other.middle)
        let (middle, middleCarry) = partial.addingReportingOverflow(lowCarry ? 1 : 0)
        return Self(high: high + other.high + (partialCarry || middleCarry ? 1 : 0), middle: middle, low: low)
    }

    /// Needs `self >= other`.
    private func subtractingWithoutReduction(_ other: Self) -> Self {
        let (low, lowBorrow) = low.subtractingReportingOverflow(other.low)
        let (partial, partialBorrow) = middle.subtractingReportingOverflow(other.middle)
        let (middle, middleBorrow) = partial.subtractingReportingOverflow(lowBorrow ? 1 : 0)
        return Self(high: high - other.high - (partialBorrow || middleBorrow ? 1 : 0), middle: middle, low: low)
    }
}
