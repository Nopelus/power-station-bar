import StationKit

/// Decides when a low charge is worth a notification: once at each level, and again only after the station
/// has been charged in between.
public struct LowBatteryWatch: Sendable {
    static let levels = [PanelState.lowBattery, 10]
    /// How far the charge has to rise above a level before that level counts again.
    static let margin = 5.0

    /// The lowest level already reported.
    private var reported: Double?

    public init() {}

    /// Returns true when the person should hear about this reading.
    public mutating func add(_ reading: Reading) -> Bool {
        guard let battery = reading.battery else { return false }
        if let last = reported {
            reported = Self.levels.filter { $0 >= last && battery <= $0 + Self.margin }.min()
        }
        guard reading.activity != .charging, let level = Self.levels.filter({ battery <= $0 }).min(),
              level < reported ?? .infinity else { return false }
        reported = level
        return true
    }
}
