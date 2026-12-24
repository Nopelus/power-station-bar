typealias Bytes = [UInt8]

/// Little-endian reads that return nil instead of trapping when the data is too short.
extension Collection<UInt8> where Index == Int {
    /// `offset` counts from the start of the collection, also for slices.
    func integer<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T? {
        let size = T.bitWidth / 8
        guard offset >= 0, count - offset >= size else { return nil }
        return (0..<size).reversed().reduce(0) { $0 << 8 | T(truncatingIfNeeded: self[startIndex + offset + $1]) }
    }

    func float(at offset: Int) -> Float? {
        integer(UInt32.self, at: offset).map(Float.init(bitPattern:))
    }
}

extension UInt16 {
    var littleEndianBytes: Bytes { [UInt8(truncatingIfNeeded: self), UInt8(self >> 8)] }
}
