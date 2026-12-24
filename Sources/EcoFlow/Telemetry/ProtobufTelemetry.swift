// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.
import StationKit

/// A field number in the model's main report, called `DisplayPropertyUpload` in most .proto files.
struct ProtobufField: Sendable {
    let number: Int
    /// -1 when the station reports power that leaves it as negative.
    var sign = 1.0
    /// Set when the field is a list of outlets to be added up: how many of them we know.
    var listCount: Int?

    static func outgoing(_ number: Int) -> Self { Self(number: number, sign: -1) }
}

extension ProtobufField: ExpressibleByIntegerLiteral {
    init(integerLiteral number: Int) { self.init(number: number) }
}

struct ProtobufMap: Sendable {
    let route: Route
    let fields: TelemetryMap<ProtobufField>
}

/// Remembers the latest value of every number a model's messages carry.
struct ProtobufDecoder: TelemetryDecoder {
    let map: ProtobufMap
    private var numbers: [Int: Double] = [:]
    private var lists: [Int: [Double]] = [:]

    init(map: ProtobufMap) { self.map = map }

    mutating func merge(_ packet: Packet) -> Bool {
        guard packet.route == map.route, let fields = ProtobufReader.fields(of: packet.payload[...])
        else { return false }
        for (number, value) in fields {
            switch value {
            case .varint(let bits):
                // Every integer we read is a (u)int32 or a bool. Negative ones arrive as 64 bits.
                numbers[number] = Double(Int32(truncatingIfNeeded: bits))
            case .fixed32(let bits):
                let float = Float(bitPattern: bits)
                if float.isFinite { numbers[number] = Double(float) }
            case .bytes(let bytes):
                // Lists of outlets are messages with one repeated field. Other nested data ends up here
                // too, but no map refers to it.
                let items = ProtobufReader.floats(field: 1, of: bytes) ?? []
                if !items.isEmpty, items.allSatisfy(\.isFinite) { lists[number] = items.map(Double.init) }
            case .fixed64:
                break
            }
        }
        return true
    }

    func reading(isSettled: Bool) -> Reading {
        map.fields.reading { field in
            guard let count = field.listCount else { return numbers[field.number].map { $0 * field.sign } }
            return lists[field.number]?.prefix(count).reduce(0) { $0 + $1 * field.sign }
        }
    }
}

// MARK: - Models

extension ProtobufMap {
    private static let displayReport = Route(source: 0x02, commandSet: 0xFE, command: 0x15)
    private static let solarOrCar: [Int: Port] = [1: .carIn, 2: .solarIn]

    /// pd335_sys.proto
    static func delta3(
        hasCarSocket: Bool = true, hasSecondDCInput: Bool = false, hasThirdUSBC: Bool = false
    ) -> Self {
        var ports: [Port: [ProtobufField]] = [
            .acIn: [54], .acOut: [.outgoing(368)],
            .usbOut: [.outgoing(9), .outgoing(10), .outgoing(11), .outgoing(12)],
        ]
        if hasThirdUSBC { ports[.usbOut]?.append(.outgoing(100)) }
        if hasCarSocket { ports[.dcOut] = [.outgoing(37)] }
        var inputs: [TelemetryMap<ProtobufField>.SharedInput] = [.init(power: 361, kind: 363, ports: solarOrCar)]
        if hasSecondDCInput { inputs.append(.init(power: 70, kind: 422, ports: solarOrCar)) }
        return Self(route: displayReport, fields: TelemetryMap(
            battery: 262, input: 3, output: 4, ports: ports, sharedInputs: inputs,
            activity: .state(282), minutesToFull: 269, minutesToEmpty: 268, temperature: 259))
    }

    /// pr705.proto. The station does not say what its DC input is connected to.
    static let river3 = Self(route: displayReport, fields: TelemetryMap(
        battery: 262, input: 3, output: 4,
        ports: [
            .acIn: [54], .dcIn: [361],
            .acOut: [.outgoing(368)], .usbOut: [.outgoing(9), .outgoing(11)], .dcOut: [.outgoing(37)],
        ],
        activity: .batteryFlow(158), minutesToFull: 269, minutesToEmpty: 268, temperature: 259))

    /// mr521.proto. Field 58 is the Power In/Out port, which works in both directions.
    static let deltaPro3 = Self(route: displayReport, fields: TelemetryMap(
        battery: 262, input: 3, output: 4,
        ports: [
            .acIn: [54, 58], .acOut: [.outgoing(55), .outgoing(56), .outgoing(57), .outgoing(58)],
            .usbOut: [.outgoing(9), .outgoing(10), .outgoing(11), .outgoing(12)], .dcOut: [.outgoing(37)],
        ],
        sharedInputs: [
            .init(power: 35, kind: 40, ports: solarOrCar),
            .init(power: 36, kind: 43, ports: solarOrCar),
        ],
        activity: .batteryFlow(158), minutesToFull: 269, minutesToEmpty: 268, temperature: 259))

    /// `AppShowHeartbeatReport` in yj751_sys.proto. Outgoing power is positive here.
    static let deltaProUltra = Self(
        route: Route(source: 0x02, commandSet: 0x02, command: 0x01),
        fields: TelemetryMap(
            battery: 21, input: 41, output: 42,
            ports: [
                .acIn: [55, 56], .solarIn: [57, 58],
                .acOut: [48, 49, 50, 51, 52, 53, 54], .usbOut: [43, 44, 45, 46], .dcOut: [47],
            ],
            activity: .chargingFlag(2)))

    /// pd100.proto. Outgoing power is positive here.
    static let deltaProUltraX = Self(route: displayReport, fields: TelemetryMap(
        battery: 262, input: 3, output: 4,
        ports: [.acIn: [94], .solarIn: [70, 361], .acOut: [ProtobufField(number: 972, listCount: 4)]],
        minutesToFull: 269, minutesToEmpty: 268, temperature: 102))
}
