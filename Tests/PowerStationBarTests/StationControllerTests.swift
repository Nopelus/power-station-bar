import Foundation
@testable import PowerStationBar
import StationKit
import StationUI
import Testing

@MainActor
private final class FakeRadio: Radio {
    var onEvent: (ConnectionMachine.Event) -> Void = { _ in }
    var isScanning = false
    var connections = 0
    func start() {}
    func startScan(for isWanted: @escaping (Advertisement) -> Bool) { isScanning = true }
    func stopScan() { isScanning = false }
    func connect(to peripheralID: String, channels: [Channel]) { connections += 1 }
    func disconnect() {}
    func write(_ data: Data, acknowledged: Bool) {}
}

private struct FakeDriver: StationDriver {
    let id = "fake", brand = "Fake", credential = Credential.accountID, channels: [Channel] = []
    func identify(_ advertisement: Advertisement) -> Station? { Station(driverID: id, id: "1", model: "Fake", support: .verified) }
    func makeSession(for station: Station, credential: String?) -> any StationSession { FakeSession() }
}

/// Every byte is a charge level.
private final class FakeSession: StationSession {
    func start() throws -> [SessionEvent] { [.ready] }
    func receive(_ data: Data) throws -> [SessionEvent] {
        var reading = Reading()
        reading.battery = data.first.map(Double.init)
        return [.reading(reading)]
    }
}

private actor FakeCredentials: CredentialStore {
    var saved: [String: String]
    init(_ saved: [String: String]) { self.saved = saved }
    func load(for driverID: String) -> String? { saved[driverID] }
    func save(_ credential: String, for driverID: String) { saved[driverID] = credential }
}

private struct FakeNotifier: Notifier {
    func requestPermission() async -> Bool { false }
    func show(title: String, message: String) {}
}

@MainActor
@Suite struct StationControllerTests {
    private let radio = FakeRadio()

    private func makeController(credentials: FakeCredentials) throws -> StationController {
        let suite = "PowerStationBarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let services = Services(
            brands: [Brand(driver: FakeDriver())], radio: radio, credentials: credentials, settings: Settings(defaults: defaults),
            history: HistoryStore(folder: .temporaryDirectory), notifier: FakeNotifier())
        return StationController(services, readingInterval: .milliseconds(200))
    }

    /// Waits until the controller gets there, for at most ten seconds.
    private func wait(for state: ConnectionState, _ controller: StationController) async throws {
        for _ in 0..<1000 where controller.machine.state != state { try await Task.sleep(for: .milliseconds(10)) }
        #expect(controller.machine.state == state)
    }

    private func pick(_ controller: StationController) {
        controller.send(.bluetooth(.on))
        controller.send(.discovered(Advertisement(peripheralID: "p")))
        controller.send(.choose(Candidate.ID(driverID: "fake", stationID: "1")))
    }

    @Test func connectsWithTheSavedAccount() async throws {
        let controller = try makeController(credentials: FakeCredentials(["fake": "1234567"]))
        pick(controller)
        try await wait(for: .connecting, controller)
        #expect(radio.connections == 1)
        #expect(!radio.isScanning)
    }

    @Test func signingInSavesTheAccount() async throws {
        let credentials = FakeCredentials([:])
        let controller = try makeController(credentials: credentials)
        pick(controller)
        try await wait(for: .needsCredential, controller)
        try await controller.signIn(driverID: "fake", accountID: "1234567")
        #expect(await credentials.saved == ["fake": "1234567"])
        radio.onEvent(.discovered(Advertisement(peripheralID: "p")))
        try await wait(for: .connecting, controller)
    }

    /// Redrawing for every packet once cost a tenth of a processor core, day and night.
    @Test func showsManyReadingsAsOne() async throws {
        let controller = try makeController(credentials: FakeCredentials(["fake": "1234567"]))
        pick(controller)
        try await wait(for: .connecting, controller)
        radio.onEvent(.subscribed)
        var shown: [Double?] = []
        controller.onChange = { shown.append(controller.machine.reading?.battery) }

        for level in UInt8(1)...50 { radio.onEvent(.received(Data([level]))) }
        // The first one makes the station live, which shows at once.
        #expect(shown == [1])
        for _ in 0..<1000 where shown.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(shown == [1, 50])

        // News other than a reading does not wait.
        radio.onEvent(.received(Data([51])))
        controller.send(.pause)
        #expect(shown.count == 3)
        try await Task.sleep(for: .milliseconds(400))
        #expect(shown.count == 3)
    }
}
