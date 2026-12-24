// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.
import Foundation
import StationKit

/// One connection: opens the channel, signs in with the owner's account and turns reports into readings.
/// Read-only: besides the handshake it sends only the requests that some models need to report at all.
final class EcoFlowSession: StationSession {
    private enum Stage { case opening, waitingForStatus, signingIn, ready }

    /// Commands of the module that decides who may connect.
    private enum Access {
        static let commandSet: UInt8 = 0x35
        static let status: UInt8 = 0x89
        static let signIn: UInt8 = 0x86
        static let accepted: UInt8 = 0
        static let wrongAccount: UInt8 = 6
    }

    /// This many unreadable packets in a row mean that the key no longer matches. A few can be left over
    /// from the previous connection.
    private static let unreadableLimit = 10
    /// How long to wait for a report that some models withhold while the hardware behind it is off.
    private static let gracePeriod = Duration.seconds(10)

    let pollInterval: TimeInterval?
    var acknowledgesWrites: Bool { channel.acknowledgesWrites }

    private let profile: ConnectionProfile
    private let signInToken: Bytes
    private let now: () -> ContinuousClock.Instant
    private var channel: any SecureChannel
    private var telemetry: any TelemetryDecoder
    private var poller: HeartbeatPoller?
    private var stage = Stage.opening
    private var readySince: ContinuousClock.Instant?
    private var unreadableCount = 0

    init(
        model: StationModel, serial: String, accountID: String, channel: any SecureChannel,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        profile = model.profile
        signInToken = Self.signInToken(accountID: accountID, serial: serial)
        telemetry = model.telemetry.makeDecoder()
        poller = profile.needsPolling ? HeartbeatPoller(packetVersion: profile.packetVersion) : nil
        pollInterval = profile.needsPolling ? HeartbeatPoller.interval : nil
        self.channel = channel
        self.now = now
    }

    func start() throws -> [SessionEvent] {
        try channel.open().flatMap(handle)
    }

    func receive(_ data: Data) throws -> [SessionEvent] {
        try channel.receive(Bytes(data), at: now()).flatMap(handle)
    }

    func poll() throws -> [SessionEvent] {
        guard stage == .ready, let request = poller?.nextRequest() else { return [] }
        return [send(request)]
    }

    static func signInToken(accountID: String, serial: String) -> Bytes {
        let digest = md5(Bytes((accountID + serial).utf8))
        return Bytes(digest.map { String(format: "%02X", $0) }.joined().utf8)
    }

    // MARK: Events

    private func handle(_ event: ChannelEvent) throws -> [SessionEvent] {
        switch event {
        case .send(let bytes):
            return [.send(Data(bytes))]
        case .opened:
            let statusRequest = send(accessPacket(Access.status))
            if channel.answersStatusFirst {
                stage = .waitingForStatus
                return [statusRequest]
            }
            return [statusRequest, signIn()]
        case .packet(let bytes):
            guard let packet = Packet(bytes, unmasking: profile.masksPayloads) else {
                unreadableCount += 1
                guard unreadableCount < Self.unreadableLimit else {
                    throw SessionError.protocolViolation("The station's packets can no longer be decrypted")
                }
                return []
            }
            unreadableCount = 0
            return try handle(packet)
        }
    }

    private func handle(_ packet: Packet) throws -> [SessionEvent] {
        if packet.source == profile.accessModule, packet.commandSet == Access.commandSet {
            return try handleAccessReply(packet)
        }
        // A station that reports data has accepted us, even if its reply got lost.
        var events = stage == .signingIn ? [becomeReady()] : []
        if let reply = poller?.reply(to: packet) { events.append(send(reply)) }
        if telemetry.merge(packet) { events.append(.reading(telemetry.reading(isSettled: isSettled))) }
        return events
    }

    private func handleAccessReply(_ packet: Packet) throws -> [SessionEvent] {
        switch stage {
        case .waitingForStatus:
            return [signIn()]
        case .signingIn where packet.command == Access.signIn:
            guard packet.payload.count == 1, let code = packet.payload.first else {
                throw SessionError.protocolViolation("The station sent an invalid sign-in reply")
            }
            switch code {
            case Access.accepted: return [becomeReady()]
            case Access.wrongAccount: throw SessionError.wrongAccount
            default: throw SessionError.refused(code: Int(code))
            }
        case .opening, .signingIn, .ready:
            return []
        }
    }

    private func signIn() -> SessionEvent {
        stage = .signingIn
        return send(accessPacket(Access.signIn, payload: signInToken))
    }

    private func becomeReady() -> SessionEvent {
        stage = .ready
        readySince = now()
        return .ready
    }

    private var isSettled: Bool {
        readySince.map { now() - $0 >= Self.gracePeriod } ?? false
    }

    private func accessPacket(_ command: UInt8, payload: Bytes = []) -> Packet {
        Packet(version: profile.packetVersion, to: profile.accessModule,
               commandSet: Access.commandSet, command: command, payload: payload)
    }

    private func send(_ packet: Packet) -> SessionEvent {
        .send(Data(channel.seal(packet)))
    }
}

/// Stands in when a session cannot be made, so that the caller gets an error at the usual place.
final class UnavailableSession: StationSession {
    private let reason: String

    init(reason: String) { self.reason = reason }

    func start() throws -> [SessionEvent] { throw SessionError.protocolViolation(reason) }
    func receive(_ data: Data) throws -> [SessionEvent] { [] }
}
