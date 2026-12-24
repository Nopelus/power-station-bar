// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.

/// How the first message travels. The choice also fixes the cipher of the whole connection.
///
/// It belongs to the firmware, not to the model: an update can move a station from one to the other.
enum Opening: Sendable {
    /// In clear, then AES-CBC.
    case plain
    /// AES-GCM from the first byte, under a key every station knows.
    case encrypted

    var other: Opening {
        self == .plain ? .encrypted : .plain
    }
}

/// A 16-byte key and a 16-byte IV.
struct Keys {
    static let size = 16

    let key: [UInt8]
    let iv: [UInt8]

    /// Takes the first 16 bytes of each source, or fails when one is shorter.
    init?(key: [UInt8], iv: [UInt8]) {
        guard key.count >= Self.size, iv.count >= Self.size else { return nil }
        self.key = Array(key.prefix(Self.size))
        self.iv = Array(iv.prefix(Self.size))
    }

    private init(publicKey key: [UInt8], iv: [UInt8]) {
        (self.key, self.iv) = (key, iv)
    }

    /// Protects the encrypted opening until both sides have agreed on their own key.
    static let wellKnown = Keys(
        publicKey: [0xb8, 0xff, 0x74, 0x22, 0x95, 0x5d, 0x4e, 0xb6, 0xd5, 0x54, 0xa2, 0xc4, 0x70, 0x28, 0x05, 0x59],
        iv: [0x6b, 0xa3, 0xe3, 0xf2, 0xf3, 0xa6, 0x0f, 0x29, 0x71, 0xce, 0x5d, 0x1f, 0xd8, 0x21, 0xcf, 0xa3]
    )
}

/// Seals and opens payloads. The protocol uses one IV for the whole connection.
struct SecureChannel {
    enum Cipher { case cbc, gcm }

    let cipher: Cipher
    let keys: Keys

    private var nonce: [UInt8] { Array(keys.iv.prefix(12)) }

    private static let authenticatedData: [UInt8] = [
        0x33, 0x22, 0x11, 0x00, 0x77, 0x66, 0x55, 0x44, 0xbb, 0xaa, 0x99, 0x88, 0xff, 0xee, 0xdd, 0xcc,
    ]

    func seal(_ payload: [UInt8]) throws -> [UInt8] {
        switch cipher {
        case .cbc: try Crypto.encryptCBC(payload, key: keys.key, iv: keys.iv)
        case .gcm: try Crypto.sealGCM(payload, key: keys.key, nonce: nonce, authenticating: Self.authenticatedData)
        }
    }

    func open(_ sealed: [UInt8]) throws -> [UInt8] {
        switch cipher {
        case .cbc: try Crypto.decryptCBC(sealed, key: keys.key, iv: keys.iv)
        case .gcm: try Crypto.openGCM(sealed, key: keys.key, nonce: nonce, authenticating: Self.authenticatedData)
        }
    }
}
