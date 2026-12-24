import Foundation
import StationKit

/// Decides what to do next about the connection. It never touches Bluetooth, timers or storage itself:
/// the app reports what happened with `handle(_:)` and carries out the returned effects in order.
@MainActor
public final class ConnectionMachine {
    public enum Event {
        case bluetooth(BluetoothAvailability)
        case discovered(Advertisement)
        /// Notifications are on: the station can hear us and we can hear it.
        case subscribed
        case received(Data)
        /// The link failed or ended.
        case disconnected(ConnectionFailure)
        case timer(TimerKind)

        case credentialLoaded(driverID: String, String?)
        case credentialUnavailable(driverID: String)
        /// The person signed in.
        case credentialChanged(driverID: String, String)

        case choose(Candidate.ID)
        case chooseAnother
        case cancelChoosing
        case pause
        /// Also means "try again now".
        case resume
        case willSleep
        case didWake
    }

    public enum Effect: Equatable {
        case startScan
        case stopScan
        case connect(peripheralID: String, channels: [Channel])
        case disconnect
        case write(Data, acknowledged: Bool)
        /// Replaces a pending timer of the same kind.
        case schedule(TimerKind, after: TimeInterval)
        case cancel(TimerKind)
        case loadCredential(driverID: String)
        /// Connect to this station without asking from now on.
        case remember(Candidate.ID)
    }

    public enum TimerKind: Hashable, Sendable {
        /// The one deadline of the current state: handshake, silence, retry or pause.
        case deadline
        /// Turns scanning off and on while the station is away.
        case scan
        case poll
    }

    public struct Timing: Sendable {
        /// How long to look for the station without rest. After that it is probably away or off.
        public var fullScan: TimeInterval = 60
        public var scanBurst: TimeInterval = 10
        public var scanRest: TimeInterval = 20
        public var handshake: TimeInterval = 25
        /// How long the person has to press the button on the station.
        public var confirmation: TimeInterval = 120
        public var silence = History.longestSilence
        public var firstRetry: TimeInterval = 2
        public var longestRetry: TimeInterval = 60
        public var pause: TimeInterval = 600

        public init() {}
    }

    public private(set) var state = ConnectionState.starting
    /// Every station found by the current search.
    public private(set) var candidates: [Candidate] = []
    /// The station on screen. Stays after the connection is lost, together with its last reading.
    public private(set) var current: Candidate?
    public private(set) var reading: Reading?
    public private(set) var updated: Date?

    /// Everything there is to show. Most events change nothing here, such as another advertisement of a known station.
    public struct Overview: Equatable {
        let state: ConnectionState
        let candidates: [Candidate]
        let current: Candidate?
        let updated: Date?

        /// True when at most the reading is new, which happens up to several times a second.
        public func isSame(exceptReading other: Self) -> Bool {
            state == other.state && candidates == other.candidates && current == other.current
        }
    }

    public var overview: Overview { Overview(state: state, candidates: candidates, current: current, updated: updated) }

    private let drivers: [any StationDriver]
    private let timing: Timing
    private let now: () -> Date

    private var remembered: Candidate.ID?
    private var credentials: [String: String] = [:]
    private var bluetooth = BluetoothAvailability.unknown
    private var isAsleep = false
    private var isChoosing = false
    private var isScanning = false
    private var session: (any StationSession)?
    private var isReady = false
    /// The handshake has already had its silent second try.
    private var hasReconnected = false
    private var retryDelay: TimeInterval
    private var effects: [Effect] = []

    /// `remembered` is the station the person used last time.
    public init(
        drivers: [any StationDriver], remembered: Candidate.ID? = nil, timing: Timing = Timing(),
        now: @escaping () -> Date = Date.init
    ) {
        (self.drivers, self.remembered, self.timing, self.now) = (drivers, remembered, timing, now)
        retryDelay = timing.firstRetry
    }

    /// True when there is a station to go back to instead of picking a new one.
    public var canCancelChoosing: Bool { isChoosing && remembered != nil }

    /// Whether an advertisement comes from a station. Everything else in range is of no interest.
    public func recognizes(_ advertisement: Advertisement) -> Bool { identify(advertisement) != nil }

    public func handle(_ event: Event) -> [Effect] {
        effects = []
        process(event)
        return effects
    }

    private func process(_ event: Event) {
        switch event {
        case .bluetooth(let availability):
            bluetooth = availability
            if case .paused = state { return }
            if !isAsleep { search() }
        case .discovered(let advertisement):
            discovered(advertisement)
        case .subscribed:
            startSession()
        case .received(let data):
            run { try $0.receive(data) }
        case .disconnected(let failure):
            if isLinked { linkEnded(failure) }
        case .timer(.deadline):
            deadlinePassed()
        case .timer(.poll):
            run { try $0.poll() }
            if session != nil { schedulePoll() }
        case .timer(.scan):
            switchScanning()

        case .credentialLoaded(let driverID, let credential):
            guard state == .readingCredential, current?.station.driverID == driverID else { return }
            guard let credential else { state = .needsCredential; return }
            credentials[driverID] = credential
            connect()
        case .credentialUnavailable(let driverID):
            guard state == .readingCredential, current?.station.driverID == driverID else { return }
            state = .credentialUnavailable
        case .credentialChanged(let driverID, let credential):
            credentials[driverID] = credential
            // A live connection to another brand has no use for this account.
            if state != .live || current?.station.driverID == driverID { searchAgain() }

        case .choose(let id):
            guard let candidate = candidates.first(where: { $0.id == id }) else { return }
            remembered = id
            effects.append(.remember(id))
            select(candidate)
        case .chooseAnother:
            isChoosing = true
            searchAgain()
        case .cancelChoosing, .resume:
            isChoosing = false
            searchAgain()
        case .pause:
            isChoosing = false
            drop()
            state = .paused(until: now() + timing.pause)
            schedule(.deadline, after: timing.pause)
        case .willSleep:
            isAsleep = true
            drop()
            if case .paused = state { return }
            state = .searching
        case .didWake:
            isAsleep = false
            wake()
        }
    }

    // MARK: Searching

    private func searchAgain() {
        retryDelay = timing.firstRetry
        hasReconnected = false
        search()
    }

    private func search() {
        drop()
        candidates = []
        switch bluetooth {
        case .unknown: state = .starting
        case .unsupported: state = .bluetoothUnsupported
        case .denied: state = .bluetoothDenied
        case .off: state = .bluetoothOff
        case .on:
            // The first connection always takes the person's consent. The station could be a neighbor's,
            // and connecting to it already sends something derived from the account.
            if isChoosing || remembered == nil {
                state = .choosing
            } else {
                state = .searching
                schedule(.scan, after: timing.fullScan)
            }
            startScan()
        }
    }

    private func switchScanning() {
        guard state == .searching else { return }
        if isScanning {
            stopScan()
            schedule(.scan, after: timing.scanRest)
        } else {
            startScan()
            schedule(.scan, after: timing.scanBurst)
        }
    }

    private func discovered(_ advertisement: Advertisement) {
        guard isScanning, let candidate = identify(advertisement) else { return }
        if let known = candidates.firstIndex(where: { $0.id == candidate.id }) {
            candidates[known] = candidate
        } else {
            candidates.append(candidate)
        }
        if state == .searching, candidate.id == remembered { select(candidate) }
    }

    private func identify(_ advertisement: Advertisement) -> Candidate? {
        for driver in drivers {
            if let station = driver.identify(advertisement) {
                return Candidate(peripheralID: advertisement.peripheralID, station: station, brand: driver.brand)
            }
        }
        return nil
    }

    private func select(_ candidate: Candidate) {
        stopScan()
        cancel(.scan)
        isChoosing = false
        if candidate.id != current?.id { (reading, updated) = (nil, nil) }
        current = candidate

        let driver = driver(of: candidate)
        if driver.credential == .none || credentials[driver.id] != nil {
            connect()
        } else {
            state = .readingCredential
            effects.append(.loadCredential(driverID: driver.id))
        }
    }

    private func driver(of candidate: Candidate) -> any StationDriver {
        guard let driver = drivers.first(where: { $0.id == candidate.station.driverID }) else {
            preconditionFailure("A driver returned a station with the ID of another driver")
        }
        return driver
    }

    // MARK: Connection

    private var isLinked: Bool { [.connecting, .confirming, .live].contains(state) }

    private func connect() {
        guard let current else { return }
        state = .connecting
        effects.append(.connect(peripheralID: current.peripheralID, channels: driver(of: current).channels))
        schedule(.deadline, after: timing.handshake)
    }

    private func startSession() {
        guard state == .connecting, session == nil, let current else { return }
        let driver = driver(of: current)
        session = driver.makeSession(for: current.station, credential: credentials[driver.id])
        run { try $0.start() }
    }

    private func run(_ step: (any StationSession) throws -> [SessionEvent]) {
        guard let session else { return }
        do {
            for event in try step(session) { apply(event) }
        } catch SessionError.wrongAccount {
            drop()
            state = .wrongAccount
        } catch SessionError.refused(let code) {
            retry(.refused(code: code))
        } catch {
            retry(.unexpectedData)
        }
    }

    private func apply(_ event: SessionEvent) {
        switch event {
        case .send(let data):
            effects.append(.write(data, acknowledged: session?.acknowledgesWrites ?? true))
        case .confirmationNeeded:
            state = .confirming
            schedule(.deadline, after: timing.confirmation)
        case .ready:
            isReady = true
            if state == .confirming { state = .connecting }
            schedule(.deadline, after: timing.silence)
            schedulePoll()
        case .reading(let reading):
            (self.reading, updated) = (reading, now())
            state = .live
            // Only now it is certain that the connection works.
            retryDelay = timing.firstRetry
            hasReconnected = false
            schedule(.deadline, after: timing.silence)
        }
    }

    private func schedulePoll() {
        if isReady, let interval = session?.pollInterval { schedule(.poll, after: interval) }
    }

    /// Some stations hang up on the first handshake and accept the next one, once the driver has switched to
    /// another variant. So the first time is not worth telling about.
    private func linkEnded(_ failure: ConnectionFailure) {
        if state == .connecting, !isReady, !hasReconnected, failure != .incompatible {
            hasReconnected = true
            drop()
            connect()
        } else {
            retry(failure)
        }
    }

    private func retry(_ failure: ConnectionFailure) {
        drop()
        state = .retrying(failure)
        schedule(.deadline, after: retryDelay)
        retryDelay = min(retryDelay * 2, timing.longestRetry)
    }

    private func deadlinePassed() {
        switch state {
        case .confirming: retry(.noResponse)
        case .connecting where !isReady: retry(.noResponse)
        case .connecting, .live: retry(.noNewData)
        // A Mac wakes for moments while it sleeps. The end of the pause then waits for the person.
        case .paused where isAsleep: break
        case .retrying, .paused: search()
        default: break
        }
    }

    private func wake() {
        // Timers may have stood still during sleep, so the pause is measured by the clock.
        if case .paused(let end) = state, end > now() {
            schedule(.deadline, after: end.timeIntervalSince(now()))
        } else {
            searchAgain()
        }
    }

    /// Ends whatever is going on. The caller decides what comes next.
    private func drop() {
        cancel(.deadline)
        cancel(.poll)
        cancel(.scan)
        stopScan()
        if isLinked { effects.append(.disconnect) }
        session = nil
        isReady = false
    }

    // MARK: Effects

    private func startScan() {
        isScanning = true
        effects.append(.startScan)
    }

    private func stopScan() {
        guard isScanning else { return }
        isScanning = false
        effects.append(.stopScan)
    }

    private func schedule(_ kind: TimerKind, after delay: TimeInterval) { effects.append(.schedule(kind, after: delay)) }
    private func cancel(_ kind: TimerKind) { effects.append(.cancel(kind)) }
}
