import Foundation
import StationKit
import StationUI

extension Services {
    /// A made-up station for screenshots and for work on the interface.
    static func demo() -> Services {
        let suite = "io.github.nopelus.power-station-bar.demo"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return Services(
            brands: [Brand(driver: DemoDriver())], radio: DemoRadio(), credentials: NoCredentials(),
            settings: Settings(defaults: defaults),
            history: HistoryStore(folder: .temporaryDirectory.appending(path: "\(suite)-\(UUID().uuidString)")),
            notifier: NoNotifications())
    }
}

private struct NoCredentials: CredentialStore {
    func load(for driverID: String) async throws -> String? { nil }
    func save(_ credential: String, for driverID: String) async throws {}
}

private struct NoNotifications: Notifier {
    func requestPermission() async -> Bool { true }
    func show(title: String, message: String) {}
}

private struct DemoDriver: StationDriver {
    let id = "demo"
    let brand = "Demo"
    let credential = Credential.none
    let channels: [Channel] = []

    func identify(_ advertisement: Advertisement) -> Station? {
        Station(driverID: id, id: "demo", model: "Demo Station", support: .verified)
    }

    func makeSession(for station: Station, credential: String?) -> any StationSession { DemoSession() }
}

private final class DemoSession: StationSession {
    let pollInterval: TimeInterval? = 2

    func start() throws -> [SessionEvent] { [.ready, .reading(reading())] }
    func receive(_ data: Data) throws -> [SessionEvent] { [] }
    func poll() throws -> [SessionEvent] { [.reading(reading())] }

    private func reading() -> Reading {
        let solar = Double.random(in: 240...280), outlets = Double.random(in: 90...110)
        var reading = Reading()
        reading.battery = 63
        reading.ports = [.acIn: 980, .solarIn: solar, .acOut: outlets, .usbOut: 35]
        (reading.input, reading.output) = (980 + solar, outlets + 35)
        (reading.activity, reading.minutesToFull) = (.charging, 42)
        return reading
    }
}

private final class DemoRadio: Radio {
    var onEvent: (ConnectionMachine.Event) -> Void = { _ in }

    func start() { report(.bluetooth(.on)) }
    func startScan(for isWanted: @escaping (Advertisement) -> Bool) { report(.discovered(Advertisement(peripheralID: "demo"))) }
    func stopScan() {}
    func connect(to peripheralID: String, channels: [Channel]) { report(.subscribed) }
    func disconnect() {}
    func write(_ data: Data, acknowledged: Bool) {}

    private func report(_ event: ConnectionMachine.Event) {
        Task { onEvent(event) }
    }
}
