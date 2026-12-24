// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.
import StationKit

/// The handshake: both sides state what they can do, agree on a key, and the station learns the time.
///
/// `CONNECT → capability → device info → method`, then one of two ways to a key:
/// - ECDH: `public key → clock`, and with the encrypted opening `registration`.
/// - AES, on older firmware: `clock`, whose reply carries the key, then `bind`.
struct Negotiation {
    enum Message {
        static let connect: UInt16 = 0x001
        static let capability: UInt16 = 0x003
        static let method: UInt16 = 0x005
        static let publicKey: UInt16 = 0x021
        static let clock: UInt16 = 0x022
        static let bind: UInt16 = 0x023
        static let registration: UInt16 = 0x027
        static let deviceInfo: UInt16 = 0x029
    }

    private enum KeyAgreement { case ecdh, aes }

    private enum Status {
        static let accepted: UInt8 = 0x00
        static let confirmationNeeded: UInt8 = 0x09
    }

    /// Names this app to the station. A station that asks for a button press remembers the name,
    /// so it has to stay the same forever. This is the one SolixBLE uses.
    private static let clientID = Array("b2dc0b17-b75d-4abf-ba6e-ec7c997c23e7".utf8)
    /// The values the phone app sends. The station ignores the first and reads the second as "no limit".
    private static let clientEncryption: [UInt8] = [0x20]
    private static let clientMTU: [UInt8] = [0x00, 0xf0]

    let opening: Opening
    /// Seals everything after the handshake. Nil until both sides have the key.
    private(set) var session: SecureChannel?
    private(set) var isAuthorized = false
    /// The station waits for its owner to press the button on it.
    private(set) var needsConfirmation = false

    private let environment: Environment
    /// Seals the handshake itself until there is a session. Nil means in clear.
    private var handshake: SecureChannel?
    private var awaited = Message.connect
    private var agreement = KeyAgreement.ecdh
    private var capability = Parameters()
    private var serial: [UInt8] = []
    private var privateKey: [UInt8] = []

    init(opening: Opening, environment: Environment) {
        self.opening = opening
        self.environment = environment
        handshake = switch opening {
        case .plain: nil
        case .encrypted: SecureChannel(cipher: .gcm, keys: .wellKnown)
        }
    }

    mutating func start() throws -> Frame {
        try request(Message.connect, [timestamp] + client)
    }

    /// Only the answer to the last request counts: a repeated one must not restart the handshake.
    func expects(_ message: UInt16) -> Bool {
        !isAuthorized && message == awaited | Frame.reply
    }

    /// Handles an expected reply and returns the next request.
    mutating func receive(_ frame: Frame, payload: [UInt8]) throws -> Frame? {
        let channel = session ?? handshake
        let plaintext = if frame.isEncrypted, let channel { try channel.open(payload) } else { payload }
        let reply = Parameters(plaintext)

        switch awaited {
        case Message.connect:
            return try request(
                Message.capability,
                [timestamp] + client + [(0xa3, Self.clientEncryption), (0xa4, Self.clientMTU)]
            )
        case Message.capability:
            try chooseAgreement(from: reply)
            return try request(Message.deviceInfo, [timestamp] + client)
        case Message.deviceInfo:
            serial = reply[0xa4] ?? []
            return try requestMethod()
        case Message.method:
            try checkAccepted(reply)
            return try agreement == .ecdh ? requestPublicKey() : requestSessionKey()
        case Message.publicKey:
            try deriveSessionKey(from: reply)
            return try request(Message.clock, clock)
        case Message.clock:
            guard agreement == .aes else {
                return try request(Message.registration, [timestamp, (0xa2, Self.clientID)])
            }
            try checkAccepted(reply)
            try installSessionKey(from: reply)
            // Probably records this app as a client of the station, as the phone app does for itself.
            // SolixBLE always sends it and treats the station as ready before the answer, so whether
            // readings would arrive without it is unknown.
            return try request(Message.bind, [timestamp] + client + [(0xa3, serial)])
        case Message.registration:
            // The station repeats this reply with "accepted" once the button is pressed.
            needsConfirmation = reply.status == Status.confirmationNeeded
            guard !needsConfirmation else { return nil }
            try checkAccepted(reply)
            isAuthorized = true
            return nil
        default:
            return nil
        }
    }

    /// The station sent readings that open with the session key, so it has accepted us.
    mutating func confirmBySessionData() {
        isAuthorized = true
    }

    // MARK: Steps

    private mutating func chooseAgreement(from reply: Parameters) throws {
        capability = reply
        let offers = (aes: reply[0xa1]?.first ?? 0, ecdh: reply[0xa3]?.first ?? 0)
        if offers.ecdh & 0x44 != 0, reply[0xa5]?.isEmpty == false {
            agreement = .ecdh
        } else if offers.aes & 0x02 != 0 {
            agreement = .aes
        } else {
            throw SessionError.protocolViolation("The station offers no known key agreement")
        }
    }

    private mutating func requestMethod() throws -> Frame {
        let method: UInt8 = switch (agreement, opening) {
        case (.aes, _): 0x02
        case (.ecdh, .plain): 0x40
        case (.ecdh, .encrypted): 0x44
        }
        var parameters = [timestamp] + client + [(0xa3, Self.clientEncryption)]
        switch opening {
        case .plain:
            parameters += [(0xa4, Self.clientMTU), (0xa5, [method])]
        case .encrypted:
            parameters += [(0xa4, capability[0xa2] ?? Self.clientMTU), (0xa5, [method])]
            if let authentication = capability[0xa5] {
                parameters.append((0xa6, authentication))
            }
        }
        return try request(Message.method, parameters)
    }

    private mutating func requestPublicKey() throws -> Frame {
        privateKey = environment.makePrivateKey()
        return try request(Message.publicKey, [(0xa1, Crypto.publicKey(for: privateKey))])
    }

    private mutating func deriveSessionKey(from reply: Parameters) throws {
        guard let publicKey = reply[0xa1] else {
            throw SessionError.protocolViolation("The station sent no public key")
        }
        let secret = try Crypto.sharedSecret(privateKey: privateKey, publicKey: publicKey)
        try installSession(Keys(key: secret, iv: Array(secret.dropFirst(Keys.size))))
        // The encrypted opening registers the client first.
        isAuthorized = opening == .plain
    }

    /// Asks for the key under a temporary one, always with CBC whatever the opening.
    private mutating func requestSessionKey() throws -> Frame {
        if opening == .plain {
            guard let keys = Keys(key: Self.clientID, iv: serial) else {
                throw SessionError.protocolViolation("The station sent no serial number")
            }
            handshake = SecureChannel(cipher: .cbc, keys: keys)
        }
        let keys = handshake?.keys ?? .wellKnown
        return try request(Message.clock, clock, through: SecureChannel(cipher: .cbc, keys: keys))
    }

    private mutating func installSessionKey(from reply: Parameters) throws {
        let iv = opening == .plain ? serial : Keys.wellKnown.iv
        try installSession(reply[0xa1].flatMap { Keys(key: $0, iv: iv) })
        isAuthorized = true
    }

    private mutating func installSession(_ keys: Keys?) throws {
        guard let keys else { throw SessionError.protocolViolation("The station sent no usable key") }
        session = SecureChannel(cipher: opening == .plain ? .cbc : .gcm, keys: keys)
    }

    private func checkAccepted(_ reply: Parameters) throws {
        guard let status = reply.status else {
            throw SessionError.protocolViolation("A handshake reply has no status")
        }
        guard status == Status.accepted else { throw SessionError.refused(code: Int(status)) }
    }

    // MARK: Requests

    private typealias Parameter = (tag: UInt8, value: [UInt8])

    private var timestamp: Parameter { (0xa1, environment.timestamp) }

    private var clock: [Parameter] {
        [timestamp] + client + [(0xa3, environment.secondsWest), (0xa5, Array(environment.posixTimeZone.utf8))]
    }

    /// Only the plain opening introduces the client in every request.
    private var client: [Parameter] {
        switch opening {
        case .plain: [(0xa2, Self.clientID)]
        case .encrypted: []
        }
    }

    private mutating func request(
        _ message: UInt16, _ parameters: [Parameter], through channel: SecureChannel? = nil
    ) throws -> Frame {
        awaited = message
        let payload = Parameters.encode(parameters)
        let channel = channel ?? session ?? handshake
        return Frame(
            channel: Frame.Channel.negotiation, message: message,
            isEncrypted: channel != nil, payload: try channel?.seal(payload) ?? payload
        )
    }
}
