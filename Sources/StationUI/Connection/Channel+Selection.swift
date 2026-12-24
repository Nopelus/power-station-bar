import StationKit

extension Channel {
    /// The first channel, in the driver's order of preference, that one of the station's services offers in full.
    /// Each element of `services` holds the characteristic UUIDs of one service.
    public static func preferred(from channels: [Channel], in services: [[String]]) -> Channel? {
        let available = services.map { Set($0.map(fullUUID)) }
        return channels.first { channel in
            available.contains { $0.isSuperset(of: [fullUUID(channel.notify), fullUUID(channel.write)]) }
        }
    }

    /// CoreBluetooth shortens standard UUIDs to four digits, drivers may write them either way.
    public static func fullUUID(_ uuid: String) -> String {
        uuid.count == 4 ? "0000\(uuid.uppercased())-0000-1000-8000-00805F9B34FB" : uuid.uppercased()
    }
}
