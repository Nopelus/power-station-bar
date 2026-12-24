import Foundation
import StationKit

/// A text for bug reports. Never contains a serial number or an account ID.
public struct DiagnosticsReport {
    public struct Entry: Sendable {
        public let time: Date
        public let state: ConnectionState
        public init(time: Date, state: ConnectionState) { (self.time, self.state) = (time, state) }
    }

    public var appVersion: String
    public var system: String
    public var station: Station?
    public var state: ConnectionState
    public var reading: Reading?
    /// Recent states, oldest first.
    public var log: [Entry]

    public init(
        appVersion: String, system: String, station: Station?, state: ConnectionState, reading: Reading?, log: [Entry]
    ) {
        (self.appVersion, self.system, self.station) = (appVersion, system, station)
        (self.state, self.reading, self.log) = (state, reading, log)
    }

    /// English on purpose: it is read by whoever fixes the bug.
    public var text: String {
        var lines = [
            "Power Station Bar \(appVersion)",
            "macOS \(system)",
            "Model: \(station.map { "\($0.model) (\($0.support.rawValue))" } ?? "none")",
            "Driver: \(station?.driverID ?? "none")",
            "State: \(state.name)",
            "Reports: \(reported)",
            "Recent states (UTC):",
        ]
        lines += log.map { "  \($0.time.formatted(.iso8601.time(includingFractionalSeconds: false))) \($0.state.name)" }
        return lines.joined(separator: "\n")
    }

    /// Which values the station sends. The values themselves say nothing about a bug.
    private var reported: String {
        guard let reading else { return "nothing" }
        var names: [String] = []
        if reading.battery != nil { names.append("battery") }
        if reading.input != nil { names.append("input") }
        if reading.output != nil { names.append("output") }
        if reading.activity != nil { names.append("activity") }
        if reading.minutesToFull != nil { names.append("minutesToFull") }
        if reading.minutesToEmpty != nil { names.append("minutesToEmpty") }
        if reading.temperature != nil { names.append("temperature") }
        names += StationKit.Port.allCases.filter { reading.ports[$0] != nil }.map(\.rawValue)
        return names.isEmpty ? "nothing" : names.joined(separator: ", ")
    }
}

extension ConnectionState {
    /// For logs and reports, without private data.
    public var name: String {
        switch self {
        case .paused: "paused"
        case .retrying(let failure): "retrying(\(failure))"
        default: "\(self)"
        }
    }
}
