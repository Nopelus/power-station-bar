import StationKit

/// Collects a model's reports. Each report carries only a part of the state.
protocol TelemetryDecoder {
    /// Returns false when the packet is not telemetry or is damaged. The state then stays as it was.
    mutating func merge(_ packet: Packet) -> Bool
    /// - Parameter isSettled: whether every report the station is going to send has had time to arrive.
    func reading(isSettled: Bool) -> Reading
}

/// Says where each part of a reading comes from. `Field` addresses one number in the reports.
struct TelemetryMap<Field: Sendable>: Sendable {
    /// A connector that takes solar panels, a car charger or something else.
    struct SharedInput: Sendable {
        let power: Field
        /// Reports what is plugged in.
        let kind: Field
        /// The port for each known kind. Any other kind, or none, counts as a plain DC input.
        let ports: [Int: Port]
    }

    enum ActivitySource: Sendable {
        /// 0 idle, 1 discharging, 2 charging.
        case state(Field)
        /// Power or current of the battery, positive while charging.
        case batteryFlow(Field)
        /// Bit 0 is set while charging. Says nothing about the rest of the time.
        case chargingFlag(Field)
    }

    let battery: Field
    let input: Field
    let output: Field
    /// The fields of a port are added up.
    let ports: [Port: [Field]]
    var sharedInputs: [SharedInput] = []
    var activity: ActivitySource?
    var minutesToFull: Field?
    var minutesToEmpty: Field?
    var temperature: Field?

    /// Beyond these limits a value is damaged or a placeholder.
    private static var plausibleTemperature: ClosedRange<Double> { -50...127 }
    private static var plausibleMinutes: ClosedRange<Double> { 0...Double(Int32.max) }

    /// - Parameter value: looks up the latest value of a field, always finite.
    func reading(_ value: (Field) -> Double?) -> Reading {
        /// Fields are defined so that power in the port's own direction is positive.
        func watts(_ field: Field) -> Double? { value(field).map { $0 > 0 ? $0 : 0 } }
        func minutes(_ field: Field?) -> Int? {
            field.flatMap(value).flatMap { Self.plausibleMinutes.contains($0) ? Int($0) : nil }
        }

        var reading = Reading()
        reading.battery = value(battery).map { min(max($0, 0), 100) }
        reading.input = watts(input)
        reading.output = watts(output)
        reading.minutesToFull = minutes(minutesToFull)
        reading.minutesToEmpty = minutes(minutesToEmpty)
        reading.temperature = temperature.flatMap(value).flatMap { Self.plausibleTemperature.contains($0) ? $0 : nil }
        reading.activity = activity.flatMap { $0.activity(value) }
            ?? Self.activity(input: reading.input, output: reading.output)
        for (port, fields) in ports {
            let known = fields.compactMap(watts)
            if !known.isEmpty { reading.ports[port] = known.reduce(0, +) }
        }
        for input in sharedInputs {
            guard let power = watts(input.power) else { continue }
            let port = value(input.kind).flatMap { Int(exactly: $0) }.flatMap { input.ports[$0] } ?? .dcIn
            reading.ports[port, default: 0] += power
        }
        return reading
    }

    /// Our own rule, not the original's: many models do not report their activity, but the difference between
    /// the totals is what goes into the battery or comes out of it.
    private static func activity(input: Double?, output: Double?) -> Reading.Activity? {
        guard let input, let output else { return nil }
        let surplus = input - output
        // Small differences are measuring noise. Without the margin a station at rest would flicker.
        guard abs(surplus) > 5 else { return .idle }
        return surplus > 0 ? .charging : .discharging
    }
}

private extension TelemetryMap.ActivitySource {
    func activity(_ value: (Field) -> Double?) -> Reading.Activity? {
        switch self {
        case .state(let field):
            switch value(field) {
            case 0: .idle
            case 1: .discharging
            case 2: .charging
            default: nil
            }
        case .batteryFlow(let field):
            value(field).map { $0 > 0 ? .charging : $0 < 0 ? .discharging : .idle }
        case .chargingFlag(let field):
            value(field).flatMap { Int(exactly: $0) }.flatMap { $0 & 1 == 1 ? .charging : nil }
        }
    }
}
