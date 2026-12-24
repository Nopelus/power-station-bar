// Ported to Swift from SolixBLE (https://github.com/flip-dots/SolixBLE), MIT License, and changed. See NOTICE.
import Foundation
import StationKit

/// One connection: the handshake, one request for readings, then whatever the station sends.
///
/// The station reports on its own when something changes, so there is nothing to poll.
final class SolixSession: StationSession {
    private let model: Model
    private let stationID: String
    private let openings: OpeningHistory
    private let environment: Environment

    private var negotiation: Negotiation
    private var reader = Frame.Reader()
    private(set) var assembler = Frame.Assembler()
    /// Everything the station has reported, because an update can hold only a part of it.
    private var telemetry = Parameters()
    private var isReady = false

    init(model: Model, stationID: String, openings: OpeningHistory, environment: Environment) {
        self.model = model
        self.stationID = stationID
        self.openings = openings
        self.environment = environment
        negotiation = Negotiation(opening: openings.next(for: stationID), environment: environment)
    }

    func start() throws -> [SessionEvent] {
        openings.sent(negotiation.opening, to: stationID)
        return [.send(try negotiation.start().encoded)]
    }

    func receive(_ data: Data) throws -> [SessionEvent] {
        do {
            return try reader.read(data).flatMap(handle)
        } catch let error as SessionError {
            throw error
        } catch {
            throw SessionError.protocolViolation("The station sent data that cannot be decrypted")
        }
    }

    /// Drops unknown messages before they reach the assembler, or a station could fill the memory
    /// with fragments.
    private func handle(_ frame: Frame) throws -> [SessionEvent] {
        let isNegotiation = isNegotiation(frame)
        guard isNegotiation || isTelemetry(frame), let payload = assembler.payload(of: frame) else { return [] }
        return try isNegotiation ? negotiate(frame, payload: payload) : readTelemetry(frame, payload: payload)
    }

    private func isTelemetry(_ frame: Frame) -> Bool {
        Frame.Channel.session.contains(frame.channel) && model.stream.messages.contains(frame.message)
    }

    /// Some models send the last handshake replies on the session channels.
    private func isNegotiation(_ frame: Frame) -> Bool {
        guard negotiation.expects(frame.message) else { return false }
        let late = [Negotiation.Message.clock, Negotiation.Message.registration].map { $0 | Frame.reply }
        return frame.channel == Frame.Channel.negotiation
            || Frame.Channel.session.contains(frame.channel) && late.contains(frame.message)
    }

    private func negotiate(_ frame: Frame, payload: [UInt8]) throws -> [SessionEvent] {
        openings.answered(negotiation.opening, by: stationID)
        let wasWaiting = negotiation.needsConfirmation
        var events: [SessionEvent] = []
        if let request = try negotiation.receive(frame, payload: payload) {
            events.append(.send(request.encoded))
        }
        if negotiation.needsConfirmation, !wasWaiting {
            events.append(.confirmationNeeded)
        }
        return try events + becomeReadyIfAuthorized()
    }

    private func readTelemetry(_ frame: Frame, payload: [UInt8]) throws -> [SessionEvent] {
        var events: [SessionEvent] = []
        var payload = payload
        if frame.isEncrypted {
            guard let session = negotiation.session else { return [] }
            do {
                payload = try session.open(payload)
            } catch where !isReady {
                // Sent before the station switched to the new key.
                return []
            }
            negotiation.confirmBySessionData()
            events += try becomeReadyIfAuthorized()
        }
        let update = Parameters(payload)
        guard isReady, !update.isEmpty else { return events }
        telemetry.merge(update)
        return events + [.reading(model.telemetry.reading(from: telemetry))]
    }

    private func becomeReadyIfAuthorized() throws -> [SessionEvent] {
        guard negotiation.isAuthorized, !isReady else { return [] }
        isReady = true
        guard let session = negotiation.session, let request = model.stream.request else { return [.ready] }
        let parameters = Parameters.encode([(0xa1, [0x21]), (0xfe, [0x03] + environment.timestamp)])
        let frame = Frame(
            channel: Frame.Channel.commands, message: request,
            isEncrypted: true, payload: try session.seal(parameters)
        )
        return [.ready, .send(frame.encoded)]
    }
}
