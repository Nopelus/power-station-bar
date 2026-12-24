// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.
import StationKit

/// Where a model keeps each value. Adding a model means writing one of these, not code.
struct TelemetryMap {
    var battery: Field
    /// Total power. Without a field for the input it is the sum of the input ports.
    var input: Field?
    var output: Field
    var ports: [Port: [Socket]] = [:]
    var temperature: Field
    /// Time to full or empty, in tenths of an hour. The activity tells which of the two.
    var remaining: Field?
    var activity: ActivitySource

    /// Part of a value. A literal such as `0xa5` means the whole value of that tag.
    struct Field: ExpressibleByIntegerLiteral {
        let tag: UInt8
        /// Counted from the start of the value, whose first byte is its type.
        let bytes: Range<Int>?

        init(_ tag: UInt8, _ bytes: Range<Int>? = nil) {
            (self.tag, self.bytes) = (tag, bytes)
        }

        init(integerLiteral tag: UInt8) {
            self.init(tag)
        }
    }

    /// One connector.
    struct Socket: ExpressibleByIntegerLiteral {
        let power: Field
        /// Set for USB sockets that can also charge the station. While one does, its power is input.
        let direction: Field?

        init(_ power: Field, direction: Field? = nil) {
            (self.power, self.direction) = (power, direction)
        }

        init(integerLiteral tag: UInt8) {
            self.init(Field(tag))
        }
    }

    enum ActivitySource {
        /// The station says it. `unplugged` is the value that only means "no power source", so the
        /// output has to tell discharging from idle.
        case reported(Field, [Int: Reading.Activity], unplugged: Int? = nil)
        /// The station does not say. The battery makes up the difference between input and output.
        case balance
    }
}

extension TelemetryMap {
    func reading(from parameters: Parameters) -> Reading {
        var reading = Reading()
        reading.battery = parameters.unsigned(battery).flatMap { (0...100).contains($0) ? Double($0) : nil }
        reading.ports = ports.compactMapValues { sockets in
            total(sockets.filter { !isCharging($0, in: parameters) }, in: parameters)
        }
        reading.ports[.usbIn] = usbInput(in: parameters)
        reading.input = input.map { parameters.unsigned($0).map(Double.init) } ?? inputTotal(of: reading.ports)
        reading.output = parameters.unsigned(output).map(Double.init)
        reading.temperature = parameters.signed(temperature).map(Double.init)
        reading.activity = activity(in: parameters, input: reading.input, output: reading.output)

        let minutes = remaining.flatMap(parameters.unsigned).map { $0 * 6 }
        switch reading.activity {
        case .charging: reading.minutesToFull = minutes
        case .discharging: reading.minutesToEmpty = minutes
        case .idle, nil: break
        }
        return reading
    }

    /// Nil when the model does not say which way its USB sockets work.
    private func usbInput(in parameters: Parameters) -> Double? {
        let sockets = ports[.usbOut, default: []].filter { $0.direction.flatMap(parameters.unsigned) != nil }
        return sockets.isEmpty ? nil : total(sockets.filter { isCharging($0, in: parameters) }, in: parameters)
    }

    private func isCharging(_ socket: Socket, in parameters: Parameters) -> Bool {
        let input = 2
        return socket.direction.flatMap(parameters.unsigned) == input
    }

    /// Zero for no sockets, because then all of the group work the other way. Nil when none is known.
    private func total(_ sockets: [Socket], in parameters: Parameters) -> Double? {
        guard !sockets.isEmpty else { return 0 }
        let values = sockets.compactMap { parameters.unsigned($0.power) }
        return values.isEmpty ? nil : Double(values.reduce(0, +))
    }

    /// Nil until every input port is known: a sum of some of them would be too low.
    private func inputTotal(of values: [Port: Double]) -> Double? {
        guard ports.keys.allSatisfy({ !$0.isInput || values[$0] != nil }) else { return nil }
        return values.filter(\.key.isInput).values.reduce(0, +)
    }

    private func activity(in parameters: Parameters, input: Double?, output: Double?) -> Reading.Activity? {
        switch activity {
        case let .reported(field, meanings, unplugged):
            guard let value = parameters.unsigned(field) else { return nil }
            guard value == unplugged else { return meanings[value] }
            return output.map { $0 > 0 ? .discharging : .idle }
        case .balance:
            guard let input, let output else { return nil }
            return input == output ? .idle : input > output ? .charging : .discharging
        }
    }
}

extension Parameters {
    /// Little-endian. All ones in two bytes or more is how a station says "unknown".
    fileprivate func unsigned(_ field: TelemetryMap.Field) -> Int? {
        guard let bytes = bytes(field), bytes.count == 1 || bytes.contains(where: { $0 != 0xff }) else { return nil }
        return bytes.reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    fileprivate func signed(_ field: TelemetryMap.Field) -> Int? {
        guard let bytes = bytes(field), let high = bytes.last else { return nil }
        return bytes.dropLast().reversed().reduce(Int(Int8(bitPattern: high))) { $0 << 8 | Int($1) }
    }

    private func bytes(_ field: TelemetryMap.Field) -> ArraySlice<UInt8>? {
        guard let value = self[field.tag] else { return nil }
        let range = field.bytes ?? 1..<max(value.count, 1)
        // No number in this protocol is longer than four bytes.
        guard (1...4).contains(range.count), range.upperBound <= value.count else { return nil }
        return value[range]
    }
}
