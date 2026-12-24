// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.
import Foundation
import StationKit

/// What an advertisement tells about a station.
struct StationIdentity: Equatable {
    let serial: String
    let encryption: Encryption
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

// MARK: - Station

extension StationIdentity {
    /// The encryption travels as the hint: only the advertisement tells it.
    var connectionHint: String { String(encryption.rawValue) }

    init?(station: Station) {
        guard let encryption = station.connectionHint.flatMap(UInt8.init).flatMap(Encryption.init) else { return nil }
        self.init(serial: station.id, encryption: encryption)
    }
}
