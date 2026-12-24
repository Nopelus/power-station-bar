import Foundation
import StationUI

/// Choices the app remembers between launches.
@MainActor
final class Settings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    /// The station the person uses.
    var station: Candidate.ID? {
        get {
            guard let saved = defaults.dictionary(forKey: "station") as? [String: String],
                  let driverID = saved["driver"], let stationID = saved["id"] else { return nil }
            return Candidate.ID(driverID: driverID, stationID: stationID)
        }
        set { defaults.set(newValue.map { ["driver": $0.driverID, "id": $0.stationID] }, forKey: "station") }
    }

    var warnsAboutLowBattery: Bool {
        get { defaults.bool(forKey: "warnsAboutLowBattery") }
        set { defaults.set(newValue, forKey: "warnsAboutLowBattery") }
    }

    var menuBarStyle: MenuBarStyle {
        get { defaults.string(forKey: "menuBarStyle").flatMap(MenuBarStyle.init) ?? .percentAndPower }
        set { defaults.set(newValue.rawValue, forKey: "menuBarStyle") }
    }
}
