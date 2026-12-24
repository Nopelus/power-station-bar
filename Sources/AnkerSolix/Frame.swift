// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.
import Foundation

/// One packet: `ff09 | length (2) | 03 | sender | channel | flags and message (2) | payload | XOR`.
struct Frame {
    enum Channel {
        static let negotiation: UInt8 = 0x01
        /// Telemetry and commands. The second one relays the phone app's traffic.
        static let session: Set<UInt8> = [0x0f, 0x11]
        static let commands: UInt8 = 0x0f
    }

    /// Marks a message as the reply to the request with the same number.
    static let reply: UInt16 = 0x800

    private static let header: [UInt8] = [0xff, 0x09]
    private static let family: UInt8 = 0x03
    private static let fragmentFlag: UInt16 = 0x8000
    private static let encryptedFlag: UInt16 = 0x4000
    /// Everything but the payload.
    private static let overhead = 10

    let channel: UInt8
    /// Twelve bits, including `reply`.
    let message: UInt16
    let isEncrypted: Bool
    let isFragment: Bool
    let payload: [UInt8]

    init(channel: UInt8, message: UInt16, isEncrypted: Bool, payload: [UInt8]) {
        (self.channel, self.message, self.isEncrypted, self.payload) = (channel, message, isEncrypted, payload)
        isFragment = false
    }

    /// Reads a whole packet. Fails on a wrong length, family or checksum.
    init?(_ bytes: ArraySlice<UInt8>) {
        let bytes = Array(bytes)
        guard bytes.count >= Self.overhead, bytes.starts(with: Self.header),
              Self.length(of: bytes[...]) == bytes.count,
              bytes[4] == Self.family,
              bytes.reduce(0, ^) == 0
        else { return nil }
        let command = UInt16(bytes[7]) << 8 | UInt16(bytes[8])
        channel = bytes[6]
        message = command & 0x0fff
        isEncrypted = command & Self.encryptedFlag != 0
        isFragment = command & Self.fragmentFlag != 0
        payload = Array(bytes[9..<bytes.count - 1])
    }

    var encoded: Data {
        let command = message | (isEncrypted ? Self.encryptedFlag : 0)
        var bytes = Self.header
        bytes += UInt16(Self.overhead + payload.count).littleEndianBytes
        bytes += [Self.family, 0x00, channel, UInt8(command >> 8), UInt8(command & 0xff)]
        bytes += payload
        bytes.append(bytes.reduce(0, ^))
        return Data(bytes)
    }

    private static func length(of bytes: ArraySlice<UInt8>) -> Int? {
        let field = bytes.dropFirst(2).prefix(2)
        guard let low = field.first, let high = field.dropFirst().first else { return nil }
        return Int(low) | Int(high) << 8
    }
}

extension Frame {
    /// Cuts a stream of notifications into packets, whatever way it was split.
    struct Reader {
        /// A station puts each packet in one notification, and Bluetooth limits those to 512 bytes.
        /// A longer length is damage, and waiting for that many bytes would stall the connection.
        private static let maximumLength = 512

        private var buffer: ArraySlice<UInt8> = []

        mutating func read(_ data: Data) -> [Frame] {
            buffer += data
            var frames: [Frame] = []
            while skipToHeader(), let length = Frame.length(of: buffer) {
                guard (Frame.overhead...Self.maximumLength).contains(length) else {
                    buffer = buffer.dropFirst()
                    continue
                }
                guard buffer.count >= length else { break }
                if let frame = Frame(buffer.prefix(length)) {
                    frames.append(frame)
                    buffer = buffer.dropFirst(length)
                } else {
                    // The length itself may be wrong, so look for the next header right after this one.
                    buffer = buffer.dropFirst()
                }
            }
            buffer = ArraySlice(Array(buffer))
            return frames
        }

        /// Drops everything before the next header, or before what may be its first half.
        private mutating func skipToHeader() -> Bool {
            while let start = buffer.firstIndex(of: Frame.header[0]) {
                buffer = buffer[start...]
                guard buffer.count >= Frame.header.count else { return false }
                if buffer.starts(with: Frame.header) { return true }
                buffer = buffer.dropFirst()
            }
            buffer = []
            return false
        }
    }

    /// Joins payloads that a station split over several packets. The first byte of each fragment
    /// holds its number, from one, and the total.
    ///
    /// Give it only messages somebody waits for: it holds one unfinished payload for each kind.
    struct Assembler {
        struct Key: Hashable {
            let channel: UInt8
            let message: UInt16
        }

        private(set) var pending: [Key: (total: UInt8, parts: [[UInt8]])] = [:]

        /// Returns the payload when it is complete. A lost fragment discards the ones before it.
        mutating func payload(of frame: Frame) -> [UInt8]? {
            guard frame.isFragment else { return frame.payload }
            guard let position = frame.payload.first else { return nil }
            let (index, total) = (position >> 4, position & 0x0f)
            let key = Key(channel: frame.channel, message: frame.message)

            // The first fragment always starts over, even when an older message was cut short.
            let earlier = index == 1 ? nil : pending[key]
            pending[key] = nil
            var parts = earlier?.parts ?? []
            guard total == earlier?.total ?? total, index <= total, Int(index) == parts.count + 1 else { return nil }
            parts.append(Array(frame.payload.dropFirst()))
            guard index == total else {
                pending[key] = (total, parts)
                return nil
            }
            return parts.flatMap { $0 }
        }
    }
}
