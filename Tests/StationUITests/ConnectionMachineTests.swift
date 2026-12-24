import Foundation
import StationKit
import StationUI
import Testing

/// Speaks in single bytes, so that a test can play the station.
private struct FakeDriver: StationDriver {
    let id: String
    let credential: Credential
    var pollInterval: TimeInterval?

    var brand: String { id.capitalized }
    var channels: [Channel] { [Channel(notify: "0003", write: "0002")] }

    /// Advertised as "<driver>:<station>".
    func identify(_ advertisement: Advertisement) -> Station? {
        guard let parts = advertisement.name?.split(separator: ":"), parts.count == 2, parts[0] == id else { return nil }
        return Station(driverID: id, id: String(parts[1]), model: "Model", support: .verified)
    }

    func makeSession(for station: Station, credential: String?) -> any StationSession {
        FakeSession(pollInterval: pollInterval, greeting: Data((credential ?? "none").utf8))
    }
}

private final class FakeSession: StationSession {
    static let ready = Data([1]), reading = Data([2]), wrongAccount = Data([3]), refusal = Data([4]), nonsense = Data([5])
    static let button = Data([6])

    let pollInterval: TimeInterval?
    private let greeting: Data

    init(pollInterval: TimeInterval?, greeting: Data) { (self.pollInterval, self.greeting) = (pollInterval, greeting) }

    func start() throws -> [SessionEvent] { [.send(greeting)] }
    func poll() throws -> [SessionEvent] { [.send(Data("poll".utf8))] }

    func receive(_ data: Data) throws -> [SessionEvent] {
        switch data {
        case Self.ready: return [.ready]
        case Self.reading:
            var reading = Reading()
            reading.battery = 63
            return [.reading(reading)]
        case Self.button: return [.confirmationNeeded]
        case Self.wrongAccount: throw SessionError.wrongAccount
        case Self.refusal: throw SessionError.refused(code: 7)
        default: throw SessionError.protocolViolation("nonsense")
        }
    }
}

@MainActor
@Suite struct ConnectionMachineTests {
    /// Lets a test move the clock.
    private final class Clock { var now = Date(timeIntervalSince1970: 1_800_000_000) }

    private let clock = Clock()
    private let peripheralID = "peripheral"
    private let channels = [Channel(notify: "0003", write: "0002")]
    private let openA = Candidate.ID(driverID: "open", stationID: "A")
    private let closedA = Candidate.ID(driverID: "closed", stationID: "A")

    private func makeMachine(remembered: Candidate.ID? = nil, pollInterval: TimeInterval? = nil) -> ConnectionMachine {
        ConnectionMachine(
            drivers: [
                FakeDriver(id: "closed", credential: .accountID, pollInterval: pollInterval),
                FakeDriver(id: "open", credential: .none, pollInterval: pollInterval),
            ],
            remembered: remembered, now: { [clock] in clock.now })
    }

    @discardableResult
    private func find(_ name: String, _ machine: ConnectionMachine) -> [ConnectionMachine.Effect] {
        machine.handle(.discovered(Advertisement(peripheralID: peripheralID, name: name)))
    }

    /// A machine in the middle of the handshake with the open station A.
    private func connectingMachine(pollInterval: TimeInterval? = nil) -> ConnectionMachine {
        let machine = makeMachine(remembered: openA, pollInterval: pollInterval)
        _ = machine.handle(.bluetooth(.on))
        find("open:A", machine)
        _ = machine.handle(.subscribed)
        return machine
    }

    /// A machine that is connected to the open station A and has a reading.
    private func liveMachine(pollInterval: TimeInterval? = nil) -> ConnectionMachine {
        let machine = connectingMachine(pollInterval: pollInterval)
        _ = machine.handle(.received(FakeSession.ready))
        _ = machine.handle(.received(FakeSession.reading))
        return machine
    }

    // MARK: Bluetooth

    @Test(arguments: [
        (BluetoothAvailability.unknown, ConnectionState.starting), (.off, .bluetoothOff), (.denied, .bluetoothDenied),
        (.unsupported, .bluetoothUnsupported), (.on, .searching),
    ])
    func followsBluetooth(availability: BluetoothAvailability, state: ConnectionState) {
        let machine = makeMachine(remembered: openA)
        let effects = machine.handle(.bluetooth(availability))
        #expect(machine.state == state)
        #expect(effects.contains(.startScan) == (availability == .on))
    }

    @Test func losesTheConnectionWhenBluetoothGoesOff() {
        let machine = liveMachine()
        let effects = machine.handle(.bluetooth(.off))
        #expect(machine.state == .bluetoothOff)
        #expect(effects.contains(.disconnect))
        #expect(machine.reading?.battery == 63)
    }

    // MARK: Choosing a station

    /// Even a station with an account gets something from us at once: a token made from the account ID.
    @Test(arguments: ["open", "closed"])
    func asksBeforeTheFirstConnection(driverID: String) {
        let machine = makeMachine()
        #expect(machine.handle(.bluetooth(.on)).last == .startScan)
        #expect(machine.state == .choosing)
        #expect(!machine.canCancelChoosing)
        #expect(find("\(driverID):A", machine) == [])

        let id = Candidate.ID(driverID: driverID, stationID: "A")
        #expect(machine.handle(.choose(id)).contains(.remember(id)))
        #expect(machine.state == (driverID == "open" ? .connecting : .readingCredential))
    }

    @Test func connectsWithAnAccount() {
        let machine = machineWaitingForCredential()
        #expect(machine.state == .readingCredential)

        let effects = machine.handle(.credentialLoaded(driverID: "closed", "1234567"))
        #expect(effects == [.connect(peripheralID: peripheralID, channels: channels), .schedule(.deadline, after: 25)])
        #expect(machine.state == .connecting)
        #expect(machine.handle(.subscribed) == [.write(Data("1234567".utf8), acknowledged: true)])

        _ = machine.handle(.received(FakeSession.ready))
        _ = machine.handle(.received(FakeSession.reading))
        #expect(machine.state == .live)
        #expect(machine.updated == clock.now)
    }

    @Test func letsThePersonChooseAmongSeveral() {
        let machine = makeMachine()
        _ = machine.handle(.bluetooth(.on))
        find("closed:A", machine)
        #expect(find("closed:B", machine) == [])
        find("closed:B", machine)
        find("open:C", machine)
        #expect(machine.candidates.map(\.station.id) == ["A", "B", "C"])

        _ = machine.handle(.choose(Candidate.ID(driverID: "closed", stationID: "B")))
        #expect(machine.current?.station.id == "B")
        #expect(machine.state == .readingCredential)
    }

    @Test func connectsToTheRememberedStationAtOnce() {
        let machine = makeMachine(remembered: openA)
        _ = machine.handle(.bluetooth(.on))
        find("open:B", machine)
        // The same ID, but from another brand.
        find("closed:A", machine)
        #expect(machine.state == .searching)
        #expect(find("open:A", machine).contains(.stopScan))
        #expect(machine.state == .connecting)
    }

    @Test func neverReplacesTheRememberedStationByItself() {
        let machine = makeMachine(remembered: openA)
        _ = machine.handle(.bluetooth(.on))
        #expect(find("closed:B", machine) == [])
        #expect(machine.state == .searching)
        #expect(machine.candidates.map(\.station.id) == ["B"])
    }

    @Test func switchesToAnotherStation() {
        let machine = liveMachine()
        let effects = machine.handle(.chooseAnother)
        #expect(effects.contains(.disconnect))
        #expect(effects.last == .startScan)
        #expect(machine.state == .choosing)
        #expect(machine.canCancelChoosing)

        find("open:A", machine)
        find("open:B", machine)
        #expect(machine.state == .choosing)
        let openB = Candidate.ID(driverID: "open", stationID: "B")
        #expect(machine.handle(.choose(openB)).contains(.remember(openB)))
        #expect(machine.reading == nil)
        #expect(machine.current?.id == openB)
    }

    @Test func goesBackWhenChoosingIsCancelled() {
        let machine = liveMachine()
        _ = machine.handle(.chooseAnother)
        _ = machine.handle(.cancelChoosing)
        #expect(machine.state == .searching)
        find("open:A", machine)
        #expect(machine.state == .connecting)
    }

    @Test func ignoresDevicesNobodyKnows() {
        let machine = makeMachine()
        _ = machine.handle(.bluetooth(.on))
        #expect(find("headphones", machine) == [])
        #expect(machine.candidates.isEmpty)
        #expect(!machine.recognizes(Advertisement(peripheralID: peripheralID, name: "headphones")))
        #expect(machine.recognizes(Advertisement(peripheralID: peripheralID, name: "open:A")))
    }

    @Test func tellsWhenThereIsSomethingNewToShow() {
        let machine = makeMachine()
        _ = machine.handle(.bluetooth(.on))
        let empty = machine.overview
        find("headphones", machine)
        #expect(machine.overview == empty)

        find("open:A", machine)
        let one = machine.overview
        #expect(one != empty)
        find("open:A", machine)
        #expect(machine.overview == one)

        let live = liveMachine()
        let reading = live.overview
        clock.now += 1
        _ = live.handle(.received(FakeSession.reading))
        #expect(live.overview != reading)
    }

    // MARK: Saving energy

    @Test func scansInIntervalsWhenTheStationIsAway() {
        let machine = makeMachine(remembered: openA)
        #expect(machine.handle(.bluetooth(.on)).contains(.schedule(.scan, after: 60)))
        find("open:B", machine)

        #expect(machine.handle(.timer(.scan)) == [.stopScan, .schedule(.scan, after: 20)])
        #expect(machine.handle(.timer(.scan)) == [.startScan, .schedule(.scan, after: 10)])
        #expect(machine.handle(.timer(.scan)) == [.stopScan, .schedule(.scan, after: 20)])
        #expect(machine.state == .searching)
        #expect(machine.candidates.count == 1)

        _ = machine.handle(.timer(.scan))
        #expect(find("open:A", machine).contains(.cancel(.scan)))
        #expect(machine.state == .connecting)
    }

    @Test func neverRestsWhileThePersonChooses() {
        let machine = makeMachine()
        #expect(machine.handle(.bluetooth(.on)).allSatisfy { if case .schedule = $0 { false } else { true } })
    }

    @Test func pausingStopsTheIntervals() {
        let machine = makeMachine(remembered: openA)
        _ = machine.handle(.bluetooth(.on))
        _ = machine.handle(.timer(.scan))
        #expect(machine.handle(.pause).contains(.cancel(.scan)))
        #expect(machine.handle(.timer(.scan)) == [])
    }

    // MARK: Accounts

    private func machineWaitingForCredential() -> ConnectionMachine {
        let machine = makeMachine(remembered: closedA)
        _ = machine.handle(.bluetooth(.on))
        find("closed:A", machine)
        return machine
    }

    @Test func asksToSignInWhenNoAccountIsSaved() {
        let machine = machineWaitingForCredential()
        #expect(machine.handle(.credentialLoaded(driverID: "closed", nil)) == [])
        #expect(machine.state == .needsCredential)

        _ = machine.handle(.credentialChanged(driverID: "closed", "7654321"))
        #expect(machine.state == .searching)
        find("closed:A", machine)
        #expect(machine.state == .connecting)
    }

    @Test func triesAgainAfterTheKeychainRefused() {
        let machine = machineWaitingForCredential()
        _ = machine.handle(.credentialUnavailable(driverID: "closed"))
        #expect(machine.state == .credentialUnavailable)
        _ = machine.handle(.resume)
        #expect(find("closed:A", machine).contains(.loadCredential(driverID: "closed")))
    }

    @Test func ignoresACredentialThatComesTooLate() {
        let machine = machineWaitingForCredential()
        _ = machine.handle(.pause)
        #expect(machine.handle(.credentialLoaded(driverID: "closed", "1234567")) == [])
        #expect(machine.state == .paused(until: clock.now + 600))
    }

    @Test func stopsWhenTheStationBelongsToAnotherAccount() {
        let machine = machineWaitingForCredential()
        _ = machine.handle(.credentialLoaded(driverID: "closed", "1234567"))
        _ = machine.handle(.subscribed)
        let effects = machine.handle(.received(FakeSession.wrongAccount))
        #expect(machine.state == .wrongAccount)
        #expect(effects.contains(.disconnect))
        // No retry: it would only fail again.
        #expect(!effects.contains { if case .schedule = $0 { true } else { false } })

        _ = machine.handle(.chooseAnother)
        find("closed:B", machine)
        #expect(machine.state == .choosing)
        #expect(machine.candidates.count == 1)
    }

    @Test func signingInElsewhereKeepsALiveConnection() {
        let machine = liveMachine()
        #expect(machine.handle(.credentialChanged(driverID: "closed", "1234567")) == [])
        #expect(machine.state == .live)
    }

    // MARK: Failures

    @Test func waitsLongerAfterEveryFailure() {
        let machine = liveMachine()
        var delays: [TimeInterval] = []
        for attempt in 0..<7 {
            // The second attempt gets its silent retry first.
            if attempt == 1 { _ = machine.handle(.disconnected(.connectionLost)) }
            for case .schedule(.deadline, let delay) in machine.handle(.disconnected(.connectionLost)) { delays.append(delay) }
            #expect(machine.state == .retrying(.connectionLost))
            #expect(machine.handle(.timer(.deadline)).last == .startScan)
            find("open:A", machine)
        }
        #expect(delays == [2, 4, 8, 16, 32, 60, 60])

        // A station that lets us in and then says nothing is still failing.
        _ = machine.handle(.subscribed)
        _ = machine.handle(.received(FakeSession.ready))
        #expect(machine.handle(.disconnected(.connectionLost)).contains(.schedule(.deadline, after: 60)))

        _ = machine.handle(.timer(.deadline))
        find("open:A", machine)
        _ = machine.handle(.subscribed)
        _ = machine.handle(.received(FakeSession.ready))
        _ = machine.handle(.received(FakeSession.reading))
        #expect(machine.handle(.disconnected(.connectionLost)).contains(.schedule(.deadline, after: 2)))
    }

    @Test func givesUpOnASilentHandshake() {
        let machine = connectingMachine()
        #expect(machine.handle(.timer(.deadline)).contains(.disconnect))
        #expect(machine.state == .retrying(.noResponse))
    }

    @Test func givesThePersonTimeToPressTheButton() {
        let machine = connectingMachine()
        #expect(machine.handle(.received(FakeSession.button)) == [.schedule(.deadline, after: 120)])
        #expect(machine.state == .confirming)

        _ = machine.handle(.received(FakeSession.ready))
        #expect(machine.state == .connecting)
        _ = machine.handle(.received(FakeSession.reading))
        #expect(machine.state == .live)
    }

    @Test func givesUpWhenNobodyPressesTheButton() {
        let machine = connectingMachine()
        _ = machine.handle(.received(FakeSession.button))
        #expect(machine.handle(.timer(.deadline)).contains(.disconnect))
        #expect(machine.state == .retrying(.noResponse))
    }

    @Test func keepsQuietAboutTheFirstDroppedHandshake() {
        let machine = connectingMachine()
        let effects = machine.handle(.disconnected(.connectionLost))
        #expect(effects.contains(.connect(peripheralID: peripheralID, channels: channels)))
        #expect(effects.last == .schedule(.deadline, after: 25))
        #expect(machine.state == .connecting)

        // A new session starts on the new link.
        #expect(machine.handle(.subscribed) == [.write(Data("none".utf8), acknowledged: true)])
        _ = machine.handle(.disconnected(.connectionLost))
        #expect(machine.state == .retrying(.connectionLost))
    }

    @Test func givesUpOnASilentStation() {
        let machine = liveMachine()
        #expect(machine.handle(.received(FakeSession.reading)) == [.schedule(.deadline, after: 90)])
        _ = machine.handle(.timer(.deadline))
        #expect(machine.state == .retrying(.noNewData))
        #expect(machine.reading?.battery == 63)
    }

    @Test(arguments: [
        (FakeSession.refusal, ConnectionFailure.refused(code: 7)), (FakeSession.nonsense, .unexpectedData),
    ])
    func reconnectsAfterAnError(data: Data, failure: ConnectionFailure) {
        let machine = liveMachine()
        #expect(machine.handle(.received(data)).contains(.disconnect))
        #expect(machine.state == .retrying(failure))
    }

    @Test func ignoresTheEndOfALinkItAlreadyDropped() {
        let machine = liveMachine()
        _ = machine.handle(.pause)
        #expect(machine.handle(.disconnected(.connectionLost)) == [])
        #expect(machine.handle(.received(FakeSession.reading)) == [])
    }

    // MARK: Polling

    @Test func pollsWhileConnected() {
        let machine = liveMachine(pollInterval: 10)
        #expect(machine.handle(.timer(.poll)) == [.write(Data("poll".utf8), acknowledged: true), .schedule(.poll, after: 10)])
        #expect(machine.handle(.pause).contains(.cancel(.poll)))
        #expect(machine.handle(.timer(.poll)) == [])
    }

    @Test func doesNotPollAStationThatReportsByItself() {
        let machine = connectingMachine()
        #expect(machine.handle(.received(FakeSession.ready)) == [.schedule(.deadline, after: 90)])
    }

    // MARK: Pause and sleep

    @Test func pausesForTenMinutes() {
        let machine = liveMachine()
        let effects = machine.handle(.pause)
        #expect(effects.contains(.disconnect))
        #expect(effects.last == .schedule(.deadline, after: 600))
        // Bluetooth coming back does not end the pause.
        #expect(machine.handle(.bluetooth(.on)) == [])
        #expect(machine.state == .paused(until: clock.now + 600))

        _ = machine.handle(.timer(.deadline))
        #expect(machine.state == .searching)
    }

    @Test func resumesOnRequest() {
        let machine = liveMachine()
        _ = machine.handle(.pause)
        #expect(machine.handle(.resume).last == .startScan)
        #expect(machine.state == .searching)
    }

    @Test func letsGoOfTheStationDuringSleep() {
        let machine = liveMachine()
        #expect(machine.handle(.willSleep).contains(.disconnect))
        #expect(machine.handle(.disconnected(.connectionLost)) == [])
        #expect(machine.handle(.bluetooth(.on)) == [])
        #expect(machine.handle(.didWake).last == .startScan)
    }

    @Test func aPauseThatEndsDuringSleepWaitsForTheMacToWake() {
        let machine = liveMachine()
        _ = machine.handle(.pause)
        _ = machine.handle(.willSleep)
        clock.now += 600
        #expect(!machine.handle(.timer(.deadline)).contains(.startScan))
        #expect(machine.handle(.didWake).contains(.startScan))
        #expect(machine.state == .searching)
    }

    @Test func pauseCountsTheTimeAsleep() {
        let machine = liveMachine()
        _ = machine.handle(.pause)
        _ = machine.handle(.willSleep)
        clock.now += 400
        #expect(machine.handle(.didWake) == [.schedule(.deadline, after: 200)])

        _ = machine.handle(.willSleep)
        clock.now += 400
        _ = machine.handle(.didWake)
        #expect(machine.state == .searching)
    }
}
