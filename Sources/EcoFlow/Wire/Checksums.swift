/// CRC-8 with polynomial 0x07. Protects the packet header.
func crc8(_ data: some Sequence<UInt8>) -> UInt8 {
    data.reduce(0) { crc, byte in
        (0..<8).reduce(crc ^ byte) { value, _ in value & 0x80 == 0 ? value << 1 : value << 1 ^ 0x07 }
    }
}

/// CRC-16/ARC. Protects whole packets and frames.
func crc16(_ data: some Sequence<UInt8>) -> UInt16 {
    data.reduce(0) { crc, byte in
        (0..<8).reduce(crc ^ UInt16(byte)) { value, _ in value & 1 == 0 ? value >> 1 : value >> 1 ^ 0xA001 }
    }
}
