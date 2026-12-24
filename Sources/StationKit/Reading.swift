/// The latest known state of a power station. `nil` means the station has not reported the value.
public struct Reading: Equatable, Sendable {
    public enum Activity: Sendable { case idle, charging, discharging }

    /// Charge level, 0–100 %.
    public var battery: Double?
    /// Total power in watts, always positive.
    public var input: Double?
    public var output: Double?
    /// Power per port in watts, always positive. Only ports the station reports are present.
    public var ports: [Port: Double] = [:]
    public var activity: Activity?
    public var minutesToFull: Int?
    public var minutesToEmpty: Int?
    /// Battery temperature in °C.
    public var temperature: Double?

    public init() {}
}

/// A group of connectors, as people see them on the station.
public enum Port: String, CaseIterable, Sendable {
    case acIn, solarIn, carIn, dcIn, usbIn
    case acOut, usbOut, dcOut

    public var isInput: Bool {
        switch self {
        case .acIn, .solarIn, .carIn, .dcIn, .usbIn: true
        case .acOut, .usbOut, .dcOut: false
        }
    }
}
