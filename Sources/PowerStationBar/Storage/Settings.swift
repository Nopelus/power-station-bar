import Foundation
import StationUI

/// Choices the app remembers between launches.
@MainActor
final class Settings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) { self.defaults = defaults }

    /// The station the person uses.
    var stationID: String? {
        get { defaults.string(forKey: "stationID") }
        set { defaults.set(newValue, forKey: "stationID") }
    }

    var menuBarStyle: MenuBarStyle {
        get { defaults.string(forKey: "menuBarStyle").flatMap(MenuBarStyle.init) ?? .percentAndPower }
        set { defaults.set(newValue.rawValue, forKey: "menuBarStyle") }
    }
}
