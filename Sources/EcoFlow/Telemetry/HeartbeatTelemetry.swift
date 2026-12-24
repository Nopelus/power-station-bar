// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.
import StationKit

/// The modules whose heartbeats we read.
enum HeartbeatKind: Hashable {
    case system, batteryManagement, mainBattery, inverter, solar
}

/// A number at a fixed place in one of the heartbeats.
struct HeartbeatField: Sendable {
    enum Format { case uint8, uint16, uint32, int32, float }

    let kind: HeartbeatKind
    let offset: Int
    let format: Format
    var scale = 1.0
    /// Whether a missing value means zero: some models send no inverter heartbeat while AC is off.
    var isZeroWhenSilent = false

    static func system(_ offset: Int, _ format: Format) -> Self {
        Self(kind: .system, offset: offset, format: format)
    }
    static func batteryManagement(_ offset: Int, _ format: Format) -> Self {
        Self(kind: .batteryManagement, offset: offset, format: format)
    }
    static func mainBattery(_ offset: Int, _ format: Format) -> Self {
        Self(kind: .mainBattery, offset: offset, format: format)
    }
    static func inverter(_ offset: Int, _ format: Format, isZeroWhenSilent: Bool = false) -> Self {
        Self(kind: .inverter, offset: offset, format: format, isZeroWhenSilent: isZeroWhenSilent)
    }
    static func solar(_ offset: Int, _ format: Format, scale: Double = 1) -> Self {
        Self(kind: .solar, offset: offset, format: format, scale: scale)
    }

    func value(in heartbeat: Bytes) -> Double? {
        let raw: Double? = switch format {
        case .uint8: heartbeat.integer(UInt8.self, at: offset).map(Double.init)
        case .uint16: heartbeat.integer(UInt16.self, at: offset).map(Double.init)
        case .uint32: heartbeat.integer(UInt32.self, at: offset).map(Double.init)
        case .int32: heartbeat.integer(Int32.self, at: offset).map(Double.init)
        case .float: heartbeat.float(at: offset).map(Double.init)
        }
        return raw.flatMap { $0.isFinite ? $0 * scale : nil }
    }
}

struct HeartbeatMap: Sendable {
    /// The address of the solar charger.
    var solarModule: UInt8 = 0x05
    let fields: TelemetryMap<HeartbeatField>

    func kind(of packet: Packet) -> HeartbeatKind? {
        switch (packet.source, packet.commandSet, packet.command) {
        case (0x02, 0x20, 0x02): .system
        case (0x03, 0x20, 0x02): .batteryManagement
        // Extra batteries share the route. The first byte is the slot, and 0 is the built-in battery.
        case (_, 0x20, 0x32): packet.payload.first == 0 ? .mainBattery : nil
        case (0x04, _, 0x02): .inverter
        case (solarModule, 0x20, 0x02): .solar
        default: nil
        }
    }
}

/// Keeps the latest heartbeat of each module. Older firmware sends shorter ones, so any value can be absent.
struct HeartbeatDecoder: TelemetryDecoder {
    let map: HeartbeatMap
    private var heartbeats: [HeartbeatKind: Bytes] = [:]

    init(map: HeartbeatMap) { self.map = map }

    mutating func merge(_ packet: Packet) -> Bool {
        guard let kind = map.kind(of: packet) else { return false }
        heartbeats[kind] = packet.payload
        return true
    }

    func reading(isSettled: Bool) -> Reading {
        map.fields.reading { field in
            heartbeats[field.kind].flatMap(field.value(in:)) ?? (isSettled && field.isZeroWhenSilent ? 0 : nil)
        }
    }
}

// MARK: - Models

// Offsets follow the packed structures in ha-ef-ble's eflib/model.
extension HeartbeatMap {
    private static let input = HeartbeatField.system(17, .uint16)
    private static let output = HeartbeatField.system(15, .uint16)
    /// Two plain USB-A, two fast USB-A and two USB-C ports.
    private static let usb = (25...30).map { HeartbeatField.system($0, .uint8) }
    private static let minutesToFull = HeartbeatField.batteryManagement(17, .uint32)
    private static let minutesToEmpty = HeartbeatField.batteryManagement(21, .uint32)
    private static let displayedCharge = HeartbeatField.batteryManagement(26, .float)
    private static let warmestCell = HeartbeatField.mainBattery(43, .uint8)

    static let delta2 = Self(fields: TelemetryMap(
        battery: displayedCharge, input: input, output: output,
        ports: [
            .acIn: [.system(112, .uint16)], .dcIn: [.system(116, .uint16)],
            .acOut: [.inverter(11, .uint16, isZeroWhenSilent: true)], .usbOut: usb, .dcOut: [.system(118, .uint16)],
        ],
        minutesToFull: minutesToFull, minutesToEmpty: minutesToEmpty, temperature: warmestCell))

    static let delta2Max = Self(fields: TelemetryMap(
        battery: displayedCharge, input: input, output: output,
        ports: [
            .acIn: [.inverter(9, .uint16)], .dcIn: [.system(120, .uint16), .system(123, .uint16)],
            .acOut: [.inverter(11, .uint16, isZeroWhenSilent: true)], .usbOut: usb, .dcOut: [.system(34, .uint8)],
        ],
        minutesToFull: minutesToFull, minutesToEmpty: minutesToEmpty, temperature: warmestCell))

    static let river2 = Self(fields: TelemetryMap(
        battery: .mainBattery(53, .float), input: input, output: output,
        ports: [
            .acIn: [.inverter(9, .uint16, isZeroWhenSilent: true)],
            .acOut: [.inverter(11, .uint16, isZeroWhenSilent: true)],
            .usbOut: [.system(25, .uint8), .system(29, .uint8)], .dcOut: [.system(34, .uint8)],
        ],
        sharedInputs: [.init(power: .solar(16, .uint16), kind: .solar(31, .uint8), ports: [1: .solarIn, 2: .carIn])],
        minutesToFull: minutesToFull, minutesToEmpty: minutesToEmpty, temperature: .mainBattery(20, .uint8)))

    /// The solar charger counts in 0.1 W, except for the Anderson port at offset 42.
    static func deltaPro(solarModule: UInt8 = 0x05) -> Self {
        Self(solarModule: solarModule, fields: TelemetryMap(
            battery: displayedCharge, input: input, output: output,
            ports: [
                .acIn: [.inverter(9, .uint16)], .dcIn: [.solar(16, .uint16, scale: 0.1)],
                .acOut: [.inverter(11, .uint16)], .usbOut: usb,
                .dcOut: [.solar(42, .uint16), .solar(52, .uint16, scale: 0.1)],
            ],
            activity: .batteryFlow(.mainBattery(16, .int32)),
            minutesToFull: minutesToFull, minutesToEmpty: minutesToEmpty, temperature: warmestCell))
    }
}
