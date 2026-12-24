// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.
import Foundation
import StationKit

/// The record Anker devices advertise under the company identifier `ffff`:
/// `version | address (6) | bind type | product type (2) | SKU (3 or 4) | capability (0 or 1)`.
struct AnkerRecord {
    /// The Bluetooth address in hex. macOS hides it, and the record is the only place that has it.
    let address: String
    let productType: UInt16
    /// The handshake the firmware asks for. Older firmware does not say.
    let opening: Opening?

    private static let company: [UInt8] = [0xff, 0xff]
    private static let encryptedCapability: UInt8 = 0x04

    init?(manufacturerData: Data?) {
        guard let data = manufacturerData.map(Array.init), data.starts(with: Self.company) else { return nil }
        let record = Array(data.dropFirst(Self.company.count))
        let skuLength: Int
        switch record.first {
        case 1: skuLength = 3
        case 2: skuLength = 4
        default: return nil
        }
        let skuEnd = 10 + skuLength
        guard record.count >= skuEnd, record[10..<skuEnd].allSatisfy({ $0 < 0x80 }) else { return nil }

        address = record[1..<7].map { String(format: "%02x", $0) }.joined()
        productType = UInt16(record[8]) << 8 | UInt16(record[9])
        opening = record.dropFirst(skuEnd).first.map {
            $0 & Self.encryptedCapability != 0 ? .encrypted : .plain
        }
    }

    /// True for Anker devices that speak the protocol of this driver.
    static func isAnker(_ advertisement: Advertisement) -> Bool {
        let services = Set(advertisement.serviceUUIDs.map(shortUUID))
        // The first F2000 hardware (1780) and one power bank (2215) use other transports.
        guard services.isDisjoint(with: ["1780", "2215"]) else { return false }
        return services.contains("ff09") || advertisement.manufacturerData?.starts(with: company) == true
    }

    /// CoreBluetooth shortens standard UUIDs to four digits, other sources spell them out.
    private static func shortUUID(_ uuid: String) -> String {
        let uuid = uuid.lowercased()
        guard uuid.hasPrefix("0000"), uuid.hasSuffix("-0000-1000-8000-00805f9b34fb") else { return uuid }
        return String(uuid.dropFirst(4).prefix(4))
    }
}
