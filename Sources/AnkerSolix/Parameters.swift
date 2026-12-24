// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.

/// The content of a message: values by tag, and in replies a status byte in front of them.
struct Parameters {
    /// Tags start here, so a lower first byte is a status.
    private static let firstTag: UInt8 = 0xa1

    let status: UInt8?
    private var values: [UInt8: [UInt8]] = [:]

    init() {
        status = nil
    }

    /// Keeps everything before the point where the bytes stop making sense.
    init(_ bytes: [UInt8]) {
        var rest = bytes[...]
        status = rest.first.flatMap { $0 < Self.firstTag ? $0 : nil }
        if status != nil {
            rest = rest.dropFirst()
        }
        while let tag = rest.popFirst(), let length = rest.popFirst().map(Int.init), rest.count >= length {
            values[tag] = Array(rest.prefix(length))
            rest = rest.dropFirst(length)
        }
    }

    var isEmpty: Bool { values.isEmpty }

    subscript(tag: UInt8) -> [UInt8]? { values[tag] }

    /// Newer values win; tags missing from `update` keep what they had.
    mutating func merge(_ update: Parameters) {
        values.merge(update.values) { $1 }
    }

    static func encode(_ parameters: [(tag: UInt8, value: [UInt8])]) -> [UInt8] {
        parameters.flatMap { [$0.tag, UInt8($0.value.count)] + $0.value }
    }
}
