/// Reads the fields of a protobuf message without a schema.
enum ProtobufReader {
    enum Value {
        case varint(UInt64)
        case fixed32(UInt32)
        case fixed64(UInt64)
        case bytes(ArraySlice<UInt8>)
    }

    /// Returns nil when the message is malformed: half of a damaged message is worth nothing.
    static func fields(of message: ArraySlice<UInt8>) -> [(number: Int, value: Value)]? {
        var rest = message
        var fields: [(number: Int, value: Value)] = []
        while !rest.isEmpty {
            guard let tag = readVarint(&rest), tag <= UInt32.max, tag >> 3 > 0,
                  let value = readValue(wireType: tag & 7, &rest)
            else { return nil }
            fields.append((Int(tag >> 3), value))
        }
        return fields
    }

    /// The items of a `repeated float`, whether the sender packed them or not.
    static func floats(field number: Int, of message: ArraySlice<UInt8>) -> [Float]? {
        fields(of: message)?.filter { $0.number == number }.flatMap { field -> [Float] in
            switch field.value {
            case .fixed32(let bits): [Float(bitPattern: bits)]
            case .bytes(let packed): stride(from: 0, to: packed.count, by: 4).compactMap(packed.float(at:))
            case .varint, .fixed64: []
            }
        }
    }

    private static func readValue(wireType: UInt64, _ rest: inout ArraySlice<UInt8>) -> Value? {
        switch wireType {
        case 0: return readVarint(&rest).map(Value.varint)
        case 1: return readInteger(&rest).map(Value.fixed64)
        case 2:
            guard let length = readVarint(&rest), length <= rest.count else { return nil }
            defer { rest = rest.dropFirst(Int(length)) }
            return .bytes(rest.prefix(Int(length)))
        case 5: return readInteger(&rest).map(Value.fixed32)
        default: return nil
        }
    }

    private static func readVarint(_ rest: inout ArraySlice<UInt8>) -> UInt64? {
        var value: UInt64 = 0
        for shift in stride(from: 0, to: 64, by: 7) {
            guard let byte = rest.popFirst() else { return nil }
            value |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return value }
        }
        return nil
    }

    private static func readInteger<T: FixedWidthInteger>(_ rest: inout ArraySlice<UInt8>) -> T? {
        guard let value = rest.integer(T.self, at: 0) else { return nil }
        rest = rest.dropFirst(T.bitWidth / 8)
        return value
    }
}
