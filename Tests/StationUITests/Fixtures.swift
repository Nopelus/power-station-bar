import Foundation
import StationKit
import StationUI

let resources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources").standardized
let languages = ["en", "ru"]

extension Localization {
    static let english = Localization(language: "en", region: "en_US")
    static let russian = Localization(language: "ru", region: "ru_RU")

    private init(language: String, region: String) {
        guard let bundle = Bundle(url: resources.appending(path: "\(language).lproj")) else {
            fatalError("No Resources/\(language).lproj")
        }
        self.init(bundle: bundle, locale: Locale(identifier: region))
    }
}

func liveState(battery: Double? = 63, input: Double? = 420, output: Double? = 39, activity: Reading.Activity? = .charging) -> PanelState {
    var reading = Reading()
    (reading.battery, reading.input, reading.output, reading.activity) = (battery, input, output, activity)
    var state = PanelState()
    (state.connection, state.reading) = (.live, reading)
    state.station = Station(driverID: "ecoflow", id: "SECRET0001", model: "DELTA 3", support: .verified)
    return state
}
