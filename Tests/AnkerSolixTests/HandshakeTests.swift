import Foundation
import StationKit
import Testing
@testable import AnkerSolix

@Suite struct HandshakeTests {
    /// Every packet has to match SolixBLE byte for byte, up to the request for readings.
    @Test(arguments: HandshakeFixture.all)
    func matchesTheOriginal(_ fixture: HandshakeFixture) throws {
        let driver = fixture.makeDriver()
        if fixture.opening == .encrypted {
            // The first connection tries in clear and gets no answer.
            #expect(try driver.makeSession(for: fixture.station, credential: nil).start().count == 1)
        }
        let session = driver.makeSession(for: fixture.station, credential: nil)
        var events = try session.start()
        for reply in fixture.received {
            #expect(!events.contains(.ready))
            events += try session.receive(Data(hex: reply))
        }
        #expect(events.sent == fixture.sent)
        #expect(events.dropLast().last == .ready)

        let update = try fixture.telemetry.flatMap { try session.receive(Data(hex: $0)) }
        #expect(update == [.reading(fixture.expected)])
    }

    @Test func waitsForTheButton() throws {
        let fixture = HandshakeFixture.encryptedECDH
        let session = try fixture.makeSession()
        for reply in fixture.received.dropLast() {
            _ = try session.receive(Data(hex: reply))
        }
        // The app has to hear about it once, however often the station repeats itself.
        #expect(try session.receive(Data(hex: HandshakeFixture.confirmationNeeded)) == [.confirmationNeeded])
        #expect(try session.receive(Data(hex: HandshakeFixture.confirmationNeeded)).isEmpty)
        #expect(try session.receive(Data(hex: HandshakeFixture.granted)).first == .ready)
    }

    @Test func readingsProveTheStationAcceptedUs() throws {
        let fixture = HandshakeFixture.encryptedECDH
        let session = try fixture.makeSession()
        for reply in fixture.received.dropLast() {
            _ = try session.receive(Data(hex: reply))
        }
        let events = try fixture.telemetry.flatMap { try session.receive(Data(hex: $0)) }
        #expect(events.first == .ready)
        #expect(events.readings == [fixture.expected])
    }

    @Test func ignoresUnreadableReadingsBeforeTheStationAcceptsUs() throws {
        let fixture = HandshakeFixture.encryptedECDH
        let session = try fixture.makeSession()
        for reply in fixture.received.dropLast() {
            _ = try session.receive(Data(hex: reply))
        }
        let frame = Frame(channel: 0x0f, message: 0x421, isEncrypted: true, payload: Array(repeating: 7, count: 32))
        #expect(try session.receive(frame.encoded).isEmpty)
        #expect(try session.receive(Data(hex: fixture.received.last!)).first == .ready)
    }

    @Test func acceptsLateRepliesOnTheSessionChannels() throws {
        let fixture = HandshakeFixture.encryptedECDH
        let session = try fixture.makeSession()
        var events: [SessionEvent] = []
        for (index, reply) in fixture.received.enumerated() {
            var bytes = [UInt8](hex: reply)
            if index >= fixture.received.count - 2 {
                bytes[6] = 0x0f
                bytes[bytes.count - 1] ^= 0x01 ^ 0x0f
            }
            events += try session.receive(Data(bytes))
        }
        #expect(events.contains(.ready))
    }

    @Test func ignoresRepeatedReplies() throws {
        let fixture = HandshakeFixture.plainECDH
        let session = try fixture.makeSession()
        #expect(try session.receive(Data(hex: fixture.received[0])).count == 1)
        #expect(try session.receive(Data(hex: fixture.received[0])).isEmpty)
        #expect(try session.receive(Data(hex: fixture.received[1])).sent == [fixture.sent[2]])
    }

    @Test func theModelWithoutAStatusRequestSendsNone() throws {
        let fixture = HandshakeFixture.plainECDH
        let session = fixture.makeDriver().makeSession(for: .test("C300 DC"), credential: nil)
        var events = try session.start()
        for reply in fixture.received {
            events += try session.receive(Data(hex: reply))
        }
        #expect(events.sent == fixture.sent.dropLast())
        #expect(events.last == .ready)
        #expect(session.pollInterval == nil)
    }

    // MARK: Refusals

    /// Replays the plain handshake up to a step and answers that step with `payload`.
    private func answer(step: Int, with payload: String) throws -> [SessionEvent] {
        let fixture = HandshakeFixture.plainECDH
        let session = try fixture.makeSession()
        for reply in fixture.received.prefix(step) {
            _ = try session.receive(Data(hex: reply))
        }
        let messages: [UInt16] = [0x801, 0x803, 0x829, 0x805, 0x821]
        let frame = Frame(channel: 1, message: messages[step], isEncrypted: false, payload: [UInt8](hex: payload))
        return try session.receive(frame.encoded)
    }

    @Test func reportsARejectedMethodWithItsCode() {
        #expect(throws: SessionError.refused(code: 5)) { try answer(step: 3, with: "05") }
    }

    @Test(arguments: [
        (1, "00a10100a202fd00a30110a40101a50102"), // no known key agreement
        (3, ""), // no status
        (4, "00"), // no public key
        (4, "00a10401020304"), // too short for one
        (4, "00a140" + String(repeating: "11", count: 64)), // not on the curve
    ])
    func rejectsRepliesThatMakeNoSense(step: Int, payload: String) {
        let error = #expect(throws: SessionError.self) { try answer(step: step, with: payload) }
        guard case .protocolViolation = error else {
            Issue.record("Unexpected error")
            return
        }
    }

    @Test func aModelThatIsNoLongerKnownFailsToStart() {
        let session = AnkerSolixDriver().makeSession(for: .test("C9000"), credential: nil)
        #expect(throws: SessionError.self) { try session.start() }
    }

    // MARK: Choosing the opening

    private func opening(of session: any StationSession) throws -> Opening {
        let first = try #require(try session.start().sent.first)
        return try #require(Frame([UInt8](hex: first)[...])).isEncrypted ? .encrypted : .plain
    }

    @Test func triesTheOtherOpeningUntilOneIsAnswered() throws {
        let fixture = HandshakeFixture.plainECDH
        let driver = fixture.makeDriver()
        #expect(try opening(of: driver.makeSession(for: fixture.station, credential: nil)) == .plain)
        #expect(try opening(of: driver.makeSession(for: fixture.station, credential: nil)) == .encrypted)
        let session = driver.makeSession(for: fixture.station, credential: nil)
        #expect(try opening(of: session) == .plain)

        _ = try session.receive(Data(hex: fixture.received[0]))
        #expect(try opening(of: driver.makeSession(for: fixture.station, credential: nil)) == .plain)
    }

    @Test func startsWithWhatTheStationAdvertises() throws {
        let driver = AnkerSolixDriver()
        let encrypted = try #require(driver.identify(.init(peripheralID: "peripheral", manufacturerData: Data(hex: "ffff0202000000000100b118444b393604"))))
        let plain = try #require(driver.identify(.init(peripheralID: "peripheral", manufacturerData: Data(hex: "ffff0202000000000200b118444b393600"))))
        #expect(try opening(of: driver.makeSession(for: encrypted, credential: nil)) == .encrypted)
        #expect(try opening(of: driver.makeSession(for: plain, credential: nil)) == .plain)
    }
}
