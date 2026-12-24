// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.

/// The envelope of encryption type 7. Starts with 0x5A5A and ends with a checksum.
struct OuterFrame {
    enum Kind: UInt8 {
        /// A plain handshake command.
        case command = 0
        /// An encrypted packet.
        case packet = 1
    }

    private static let prefix: Bytes = [0x5A, 0x5A]
    private static let headerLength = 6
    private static let checksumLength = 2

    let isCommand: Bool
    let body: Bytes

    static func encode(_ kind: Kind, _ body: Bytes) -> Bytes {
        let bytes = prefix + [kind.rawValue << 4, 0x01]
            + UInt16(body.count + checksumLength).littleEndianBytes + body
        return bytes + crc16(bytes).littleEndianBytes
    }

    static func scan(_ bytes: ArraySlice<UInt8>) -> FrameBuffer.Scan<OuterFrame> {
        guard prefix.starts(with: bytes.prefix(prefix.count)) else { return .skip(1) }
        guard let length = bytes.integer(UInt16.self, at: 4).map(Int.init) else { return .incomplete }
        guard length >= checksumLength, length <= FrameBuffer.maximumLength else { return .skip(prefix.count) }
        let frame = bytes.prefix(headerLength + length)
        guard frame.count == headerLength + length else { return .incomplete }
        guard crc16(frame.dropLast(checksumLength)) == frame.integer(UInt16.self, at: frame.count - checksumLength)
        else { return .skip(prefix.count) }
        let isCommand = frame[frame.startIndex + 2] >> 4 == Kind.command.rawValue
        let body = Bytes(frame.dropFirst(headerLength).dropLast(checksumLength))
        return .frame(OuterFrame(isCommand: isCommand, body: body), length: frame.count)
    }
}
