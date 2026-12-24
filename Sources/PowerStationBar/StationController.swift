import Foundation
import OSLog
import StationKit
import StationUI

extension Logger {
    init(category: String) { self.init(subsystem: "io.github.nopelus.power-station-bar", category: category) }
}

/// Runs the connection: passes events to the machine and carries out its effects.
@MainActor
final class StationController {
    let machine: ConnectionMachine
    /// Called when there is something new to show.
    var onChange: () -> Void = {}
    /// The latest states, for diagnostics.
    private(set) var log: [DiagnosticsReport.Entry] = []

    private let radio: any Radio
    private let credentials: any CredentialStore
    private let settings: Settings
    private let logger = Logger(category: "connection")
    /// Some stations report several times a second, and nobody can read that fast.
    private let readingInterval: Duration
    private var pendingChange: Task<Void, Never>?
    private var timers: [ConnectionMachine.TimerKind: Task<Void, Never>] = [:]

    init(_ services: Services, readingInterval: Duration = .seconds(2)) {
        self.readingInterval = readingInterval
        machine = ConnectionMachine(drivers: services.brands.map(\.driver), remembered: services.settings.station)
        (radio, credentials, settings) = (services.radio, services.credentials, services.settings)
        radio.onEvent = { [weak self] in self?.send($0) }
    }

    func start() { radio.start() }

    func send(_ event: ConnectionMachine.Event) {
        let (state, overview) = (machine.state, machine.overview)
        machine.handle(event).forEach(perform)
        if machine.state != state { record(machine.state) }
        if !machine.overview.isSame(exceptReading: overview) {
            pendingChange?.cancel()
            pendingChange = nil
            onChange()
        } else if machine.overview != overview {
            showReadingSoon()
        }
    }

    /// Shows the latest of the readings that arrive within the interval.
    private func showReadingSoon() {
        guard pendingChange == nil else { return }
        pendingChange = Task { [weak self, readingInterval] in
            try? await Task.sleep(for: readingInterval)
            guard !Task.isCancelled, let self else { return }
            pendingChange = nil
            onChange()
        }
    }

    /// Saves an account ID and connects with it.
    func signIn(driverID: String, accountID: String) async throws {
        try await credentials.save(accountID, for: driverID)
        send(.credentialChanged(driverID: driverID, accountID))
    }

    private func record(_ state: ConnectionState) {
        logger.notice("\(state.name, privacy: .public)")
        log = log.suffix(19) + [.init(time: Date(), state: state)]
    }

    private func perform(_ effect: ConnectionMachine.Effect) {
        switch effect {
        case .startScan: radio.startScan { [machine] in machine.recognizes($0) }
        case .stopScan: radio.stopScan()
        case .connect(let peripheralID, let channels):
            if let station = machine.current?.station {
                logger.notice("found \(station.model, privacy: .public) \(station.id, privacy: .private(mask: .hash))")
            }
            radio.connect(to: peripheralID, channels: channels)
        case .disconnect: radio.disconnect()
        case .write(let data, let acknowledged): radio.write(data, acknowledged: acknowledged)
        case .schedule(let kind, let delay): schedule(kind, after: delay)
        case .cancel(let kind): timers.removeValue(forKey: kind)?.cancel()
        case .loadCredential(let driverID): loadCredential(driverID)
        case .remember(let station): settings.station = station
        }
    }

    private func schedule(_ kind: ConnectionMachine.TimerKind, after delay: TimeInterval) {
        timers[kind]?.cancel()
        timers[kind] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.send(.timer(kind)) }
        }
    }

    private func loadCredential(_ driverID: String) {
        Task {
            do {
                send(.credentialLoaded(driverID: driverID, try await credentials.load(for: driverID)))
            } catch {
                logger.error("credential: \(String(describing: error), privacy: .public)")
                send(.credentialUnavailable(driverID: driverID))
            }
        }
    }
}
