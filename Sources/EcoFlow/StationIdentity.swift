import Foundation
import StationKit

/// What an advertisement tells about a station, and what its identifier has to keep for the next connection.
struct StationIdentity: Equatable {
    let serial: String
    let encryption: Encryption

    init(serial: String, encryption: Encryption) {
        (self.serial, self.encryption) = (serial, encryption)
    }
}

// MARK: - Advertisement

extension StationIdentity {
    private static let company: UInt16 = 0xB5B5
    /// Offsets include the two bytes of the company identifier.
    private static let serialRange = 3..<19
    private static let flagsOffset = 24

    /// nil when the data is not from EcoFlow or asks for an encryption we do not know.
    init?(manufacturerData: Data) {
        let bytes = Bytes(manufacturerData)
        guard bytes.integer(UInt16.self, at: 0) == Self.company, bytes.count >= Self.serialRange.upperBound
        else { return nil }
        let characters = bytes[Self.serialRange].drop { $0 == 0 }.prefix { $0 != 0 }
        guard let serial = Self.validSerial(characters) else { return nil }

        // Stations that advertise no flags use a session key.
        var encryption: Encryption? = .sessionKey
        if let flags = bytes.integer(UInt8.self, at: Self.flagsOffset) {
            encryption = Encryption(rawValue: flags >> 3 & 0b111)
        }
        guard let encryption else { return nil }
        self.init(serial: serial, encryption: encryption)
    }

    private static func validSerial(_ characters: some Collection<UInt8>) -> String? {
        let digits = UInt8(ascii: "0")...UInt8(ascii: "9"), letters = UInt8(ascii: "A")...UInt8(ascii: "Z")
        guard !characters.isEmpty, characters.allSatisfy({ digits.contains($0) || letters.contains($0) })
        else { return nil }
        return String(decoding: characters, as: UTF8.self)
    }
}

// MARK: - Identifier

extension StationIdentity {
    private static let separator: Character = "-"

    /// The serial number, followed by the encryption when it is not the usual one: the app gives back
    /// only this string when it connects, and the encryption is not known from anything else.
    var id: String {
        encryption == .sessionKey ? serial : "\(serial)\(Self.separator)\(encryption.rawValue)"
    }

    init?(id: String) {
        let parts = id.split(separator: Self.separator, maxSplits: 1, omittingEmptySubsequences: false)
        guard let serial = Self.validSerial(Bytes(parts[0].utf8)) else { return nil }
        guard parts.count > 1 else {
            self.init(serial: serial, encryption: .sessionKey)
            return
        }
        guard let encryption = UInt8(parts[1]).flatMap(Encryption.init) else { return nil }
        self.init(serial: serial, encryption: encryption)
    }
}
