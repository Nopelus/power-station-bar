// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.

/// A command or a report, the unit all EcoFlow modules exchange. Starts with 0xAA.
struct Packet: Equatable {
    /// The address of the phone app, which is what we act as.
    static let appAddress: UInt8 = 0x21
    static let prefix: UInt8 = 0xAA

    let version: UInt8
    let source: UInt8
    let destination: UInt8
    let commandSet: UInt8
    let command: UInt8
    let payload: Bytes

    /// A packet from us to one of the station's modules.
    init(version: UInt8, to destination: UInt8, commandSet: UInt8, command: UInt8, payload: Bytes = []) {
        (self.version, self.source, self.destination) = (version, Self.appAddress, destination)
        (self.commandSet, self.command, self.payload) = (commandSet, command, payload)
    }

    /// Version 2 or 3. We never write version 4.
    func encoded() -> Bytes {
        var bytes: Bytes = [Self.prefix, version] + UInt16(payload.count).littleEndianBytes
        bytes.append(crc8(bytes))
        bytes += [0x0D, 0, 0, 0, 0, 0, 0, source, destination]
        if version >= 3 { bytes += [1, 1] }
        bytes += [commandSet, command] + payload
        return bytes + crc16(bytes).littleEndianBytes
    }

    // MARK: Decoding

    /// - Parameter unmasking: whether the model hides payloads by XOR with the first sequence byte.
    init?(_ bytes: Bytes, unmasking: Bool) {
        guard bytes.count >= 18, bytes[0] == Self.prefix, crc8(bytes[..<4]) == bytes[4],
              let length = bytes.integer(UInt16.self, at: 2).map(Int.init)
        else { return nil }
        if bytes[1] == 4 {
            self.init(version4: bytes, length: length)
        } else {
            self.init(version2Or3: bytes, length: length, unmasking: unmasking)
        }
    }

    private init?(version2Or3 bytes: Bytes, length: Int, unmasking: Bool) {
        // Versions 0x12 and 0x13 end the payload with 0xBBBB and have no valid checksum.
        let hasEndMark = bytes[1] & 0x10 != 0
        let payloadStart: Int
        switch bytes[1] & 0x0F {
        case 2: payloadStart = 16
        case 3: payloadStart = 18
        default: return nil
        }
        guard hasEndMark || bytes.suffix(2) == Self.endMark || Self.hasValidChecksum(bytes),
              payloadStart + length <= bytes.count
        else { return nil }

        var payload = Bytes(bytes[payloadStart..<payloadStart + length])
        let mask = bytes[6]
        if unmasking, mask != 0 { payload = payload.map { $0 ^ mask } }
        if hasEndMark, payload.suffix(2) == Self.endMark { payload.removeLast(2) }

        (version, source, destination) = (bytes[1], bytes[12], bytes[13])
        (commandSet, command) = (bytes[payloadStart - 2], bytes[payloadStart - 1])
        self.payload = payload
    }

    /// Battery packs of the largest stations send these. The header checksum masks everything after
    /// the first 8 bytes, and a second key masks the payload.
    private init?(version4 bytes: Bytes, length: Int) {
        guard length >= 8, bytes.count == 8 + length + 2, Self.hasValidChecksum(bytes) else { return nil }
        let body = bytes[8..<8 + length].map { $0 ^ bytes[4] }
        version = bytes[1]
        (source, destination, commandSet, command) = (body[4], body[5], body[6], body[7])
        payload = body[8...].map { $0 ^ bytes[7] }
    }

    private static let endMark: ArraySlice<UInt8> = [0xBB, 0xBB]

    private static func hasValidChecksum(_ bytes: Bytes) -> Bool {
        crc16(bytes.dropLast(2)) == bytes.integer(UInt16.self, at: bytes.count - 2)
    }

    /// The length of the whole packet, read from its first 5 bytes. nil when they are not a header.
    static func encodedLength(header: ArraySlice<UInt8>) -> Int? {
        let header = Bytes(header.prefix(5))
        guard header.count == 5, header[0] == prefix, crc8(header[..<4]) == header[4],
              let length = header.integer(UInt16.self, at: 2).map(Int.init)
        else { return nil }
        if header[1] == 4 { return 8 + length + 2 }
        return (header[1] & 0x0F >= 3 ? 20 : 18) + length
    }
}

/// Says what a report contains: who sent it and with which command.
struct Route: Hashable {
    let source, commandSet, command: UInt8
}

extension Packet {
    var route: Route { Route(source: source, commandSet: commandSet, command: command) }
}
