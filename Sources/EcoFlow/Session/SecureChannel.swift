// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.
import StationKit

/// How a station protects its packets. The advertisement tells which one it uses.
enum Encryption: UInt8 {
    case none = 0
    /// AES with a key made from the serial number.
    case serialKey = 1
    /// AES with a key agreed on for every connection.
    case sessionKey = 7

    func makeChannel(serial: String) -> any SecureChannel {
        switch self {
        case .none: DirectChannel(cipher: nil)
        case .serialKey: DirectChannel(serial: serial)
        case .sessionKey: SessionKeyChannel()
        }
    }
}

/// Carries packets over Bluetooth: framing, encryption and the key exchange.
protocol SecureChannel {
    /// Whether the station has to answer the status request before we may sign in.
    var answersStatusFirst: Bool { get }
    var acknowledgesWrites: Bool { get }

    mutating func open() -> [ChannelEvent]
    mutating func receive(_ data: Bytes, at now: ContinuousClock.Instant) throws -> [ChannelEvent]
    /// Returns the bytes to write. Call it only after `.opened`.
    func seal(_ packet: Packet) -> Bytes
}

enum ChannelEvent: Equatable {
    /// Write these bytes to go on with the key exchange.
    case send(Bytes)
    /// Packets can flow in both directions.
    case opened
    /// One decrypted packet, not checked yet.
    case packet(Bytes)
}

/// Encryption types 0 and 1: packets go without an envelope, and the key, if any, is known in advance.
struct DirectChannel: SecureChannel {
    private static let headerLength = 5

    let answersStatusFirst = false
    let acknowledgesWrites = false
    private let cipher: BlockCipher?
    private var buffer = FrameBuffer()

    init(cipher: BlockCipher?) { self.cipher = cipher }

    init(serial: String) {
        self.init(cipher: BlockCipher(key: md5(Bytes(serial.utf8)), iv: md5(Bytes(serial.utf8.reversed()))))
    }

    mutating func open() -> [ChannelEvent] { [.opened] }

    mutating func receive(_ data: Bytes, at now: ContinuousClock.Instant) -> [ChannelEvent] {
        buffer.feed(data, at: now, scan: scan).map(ChannelEvent.packet)
    }

    /// The header stays readable, because the other side needs the length to find the end.
    func seal(_ packet: Packet) -> Bytes {
        let bytes = packet.encoded()
        guard let cipher else { return bytes }
        return bytes.prefix(Self.headerLength) + cipher.encryptZeroPadded(Bytes(bytes.dropFirst(Self.headerLength)))
    }

    private func scan(_ bytes: ArraySlice<UInt8>) -> FrameBuffer.Scan<Bytes> {
        guard bytes.first == Packet.prefix else { return .skip(1) }
        guard bytes.count >= Self.headerLength else { return .incomplete }
        guard let packetLength = Packet.encodedLength(header: bytes), packetLength <= FrameBuffer.maximumLength
        else { return .skip(1) }

        let bodyLength = packetLength - Self.headerLength
        let frameLength = Self.headerLength
            + (cipher == nil ? bodyLength : bodyLength.roundedUp(toMultipleOf: aesBlockSize))
        guard bytes.count >= frameLength else { return .incomplete }
        let header = bytes.prefix(Self.headerLength)
        let body = Bytes(bytes.prefix(frameLength).dropFirst(Self.headerLength))
        let plainBody = cipher.map { $0.decrypt(body) } ?? body
        return .frame(Bytes(header) + plainBody.prefix(bodyLength), length: frameLength)
    }
}

/// Encryption type 7: a Diffie-Hellman exchange protects the parts of a session key, which protects the rest.
struct SessionKeyChannel: SecureChannel {
    private enum Stage {
        case exchangingPublicKeys
        case receivingSessionKey(exchangeCipher: BlockCipher)
        case open(BlockCipher)
    }

    private enum Command {
        static let publicKey: UInt8 = 1
        static let sessionKey: UInt8 = 2
    }

    let answersStatusFirst = true
    let acknowledgesWrites = true
    private let keyPair: Secp160r1.KeyPair
    private var stage = Stage.exchangingPublicKeys
    private var buffer = FrameBuffer()

    init(keyPair: Secp160r1.KeyPair = .init()) { self.keyPair = keyPair }

    mutating func open() -> [ChannelEvent] {
        [.send(OuterFrame.encode(.command, [Command.publicKey, 0] + keyPair.publicKey))]
    }

    mutating func receive(_ data: Bytes, at now: ContinuousClock.Instant) throws -> [ChannelEvent] {
        try buffer.feed(data, at: now, scan: OuterFrame.scan).flatMap { try handle($0) }
    }

    func seal(_ packet: Packet) -> Bytes {
        guard case .open(let cipher) = stage else { preconditionFailure("The channel is not open") }
        return OuterFrame.encode(.packet, cipher.encryptPKCS7(packet.encoded()))
    }

    /// Frames that do not belong to the current stage are ignored: some stations repeat their replies.
    private mutating func handle(_ frame: OuterFrame) throws -> [ChannelEvent] {
        switch stage {
        case .exchangingPublicKeys:
            guard frame.isCommand, frame.body.first == Command.publicKey, frame.body.count >= 43 else { return [] }
            guard let secret = keyPair.sharedSecret(with: Bytes(frame.body[3..<43])) else {
                throw SessionError.protocolViolation("The station sent an invalid public key")
            }
            stage = .receivingSessionKey(exchangeCipher: BlockCipher(key: Bytes(secret.prefix(16)), iv: md5(secret)))
            return [.send(OuterFrame.encode(.command, [Command.sessionKey]))]

        case .receivingSessionKey(let exchangeCipher):
            guard frame.isCommand, frame.body.first == Command.sessionKey, frame.body.count >= 33 else { return [] }
            let parts = exchangeCipher.decryptPKCS7(Bytes(frame.body.dropFirst()))
            guard parts.count >= 18,
                  let key = Self.sessionKey(random: parts[..<16], seed: (parts[16], parts[17]))
            else { throw SessionError.protocolViolation("The station sent an invalid session key") }
            stage = .open(BlockCipher(key: key, iv: exchangeCipher.iv))
            return [.opened]

        case .open(let cipher):
            guard !frame.isCommand else { return [] }
            return [.packet(cipher.decryptPKCS7(frame.body))]
        }
    }

    /// The seed picks 16 bytes of the key table. nil when it points outside.
    static func sessionKey(random: ArraySlice<UInt8>, seed: (UInt8, UInt8)) -> Bytes? {
        let position = Int(seed.0) * 0x10 + Int(seed.1 &- 1) * 0x100
        guard position + 16 <= keyTable.count else { return nil }
        return md5(Bytes(keyTable[position..<position + 16]) + random)
    }
}
