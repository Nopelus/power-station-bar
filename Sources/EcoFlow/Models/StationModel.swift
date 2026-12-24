// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.
import StationKit

/// One entry of the catalogue.
struct StationModel: Sendable {
    let name: String
    /// Beginnings of the serial numbers.
    let serialPrefixes: [String]
    var support = Station.Support.untested
    let profile: ConnectionProfile
    let telemetry: TelemetryFamily
}

/// How to talk to a model, apart from the encryption, which the station advertises.
struct ConnectionProfile: Sendable {
    /// The version of the packets we write. Stations reply with their own.
    var packetVersion: UInt8 = 3
    /// The address of the module that signs us in.
    var accessModule: UInt8 = 0x35
    /// Whether payloads are masked with the packet's sequence number.
    var masksPayloads = true
    /// Whether the station reports only what it is asked for.
    var needsPolling = false

    static let version3 = ConnectionProfile()
    static let version2 = ConnectionProfile(packetVersion: 2)
    static let version2Unmasked = ConnectionProfile(packetVersion: 2, masksPayloads: false)
    static let deltaPro = ConnectionProfile(packetVersion: 2, accessModule: 0x32, needsPolling: true)
}

/// Which reports a model sends and where the values are in them.
enum TelemetryFamily: Sendable {
    /// Protobuf messages with numbered fields.
    case protobuf(ProtobufMap)
    /// Binary heartbeats with values at fixed offsets, one per module.
    case heartbeats(HeartbeatMap)

    func makeDecoder() -> any TelemetryDecoder {
        switch self {
        case .protobuf(let map): ProtobufDecoder(map: map)
        case .heartbeats(let map): HeartbeatDecoder(map: map)
        }
    }
}
