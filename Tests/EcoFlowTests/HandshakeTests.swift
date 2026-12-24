import Foundation
import StationKit
import Testing
@testable import EcoFlow

struct HandshakeTests {
    // MARK: Against recordings of the original

    @Test(arguments: transcriptFixtures) func writesTheSameBytesAsTheOriginal(_ fixture: TranscriptFixture) throws {
        let encryption = try #require(Encryption(rawValue: fixture.encryption))
        let keyPair = try #require(Secp160r1.KeyPair(privateKey: Bytes(1...20)))
        let channel = encryption == .sessionKey
            ? SessionKeyChannel(keyPair: keyPair) : encryption.makeChannel(serial: fixture.serial)
        let session = makeSession(serial: fixture.serial, channel: channel)

        var events = try session.start()
        for case .receive(let data) in fixture.steps { events += try session.receive(Data(hex(data))) }

        let expected = fixture.steps.compactMap { if case .send(let data) = $0 { hex(data) } else { nil } }
        #expect(events.sent == expected)
        #expect(events.filter { $0 == .ready }.count == 1)
    }

    @Test func wakesAndPollsTheDeltaProLikeTheOriginal() throws {
        let session = makeSession(serial: "DCATEST000000001", channel: DirectChannel(cipher: nil))
        #expect(session.pollInterval == 0.35)
        _ = try session.start()
        #expect(try session.poll().isEmpty)

        var sent: [Bytes] = []
        func receive(_ command: (set: UInt8, id: UInt8)) throws {
            sent += try session.receive(Data(report(source: 3, commandSet: command.set, command: command.id, payload: [1]))).sent
        }
        try receive((0x03, 0x0E))
        try receive((0x03, 0x0E))
        #expect(try session.poll().isEmpty)
        try receive((0x32, 0x05))
        try receive((0x32, 0x05))
        for _ in 0..<6 { sent += try session.poll().sent }
        #expect(sent == pollingFixture.map(hex))
    }

    // MARK: Against a station written for the test

    @Test func signsInWithRandomKeys() throws {
        var station = FakeStation()
        let session = makeSession()
        let events = try converse(session, &station)
        #expect(events.last == .ready)
        #expect(events.filter { $0 == .ready }.count == 1)
        #expect(station.received.map(\.command) == [0x89, 0x86])
        #expect(session.pollInterval == nil)
        #expect(try session.poll().isEmpty)
    }

    @Test func wrongAccountIsReported() {
        var station = FakeStation()
        station.signInReply = [6]
        #expect(throws: SessionError.wrongAccount) { try converse(makeSession(), &station) }
    }

    @Test(arguments: [1, 2, 3, 4, 5, 7, 99] as [UInt8]) func refusalCarriesTheCode(code: UInt8) {
        var station = FakeStation()
        station.signInReply = [code]
        #expect(throws: SessionError.refused(code: Int(code))) { try converse(makeSession(), &station) }
    }

    @Test(arguments: [[], [0, 0]] as [Bytes]) func malformedSignInReplyIsAViolation(reply: Bytes) {
        var station = FakeStation()
        station.signInReply = reply
        expectViolation { _ = try converse(makeSession(), &station) }
    }

    @Test func seedOutsideTheTableIsAViolation() {
        var station = FakeStation(seed: (255, 0))
        expectViolation { _ = try converse(makeSession(), &station) }
    }

    @Test func invalidPublicKeyIsAViolation() throws {
        let session = makeSession()
        _ = try session.start()
        let reply = OuterFrame.encode(.command, [1, 0, 0] + Bytes(repeating: 1, count: 40))
        expectViolation { _ = try session.receive(Data(reply)) }
    }

    @Test func repeatedHandshakeRepliesAreIgnored() throws {
        var station = FakeStation()
        let session = makeSession()
        let keyReply = station.answer(try session.start().sent[0])[0]
        let sessionKeyRequest = try session.receive(Data(keyReply)).sent
        #expect(try session.receive(Data(keyReply)).isEmpty)
        let sessionKeyReply = station.answer(sessionKeyRequest[0])[0]
        #expect(try session.receive(Data(sessionKeyReply)).sent.count == 1)
        #expect(try session.receive(Data(sessionKeyReply + keyReply)).isEmpty)
    }

    /// The reply can get lost, and a station that reports data has accepted us anyway.
    @Test func firstReportCountsAsAcceptance() throws {
        let session = makeSession(channel: DirectChannel(cipher: nil))
        _ = try session.start()
        let battery = report(payload: [0xB5, 0x10, 0, 0, 0x48, 0x42]) // field 262 = 50
        #expect(try session.receive(Data(battery)) == [.ready, .reading(reading(battery: 50))])
        let reply = report(source: 0x35, commandSet: 0x35, command: 0x86, payload: [0])
        #expect(try session.receive(Data(reply)).isEmpty)
    }

    /// Answering would set the station's clock.
    @Test func timeRequestIsNotAnswered() throws {
        let session = makeSession(channel: DirectChannel(cipher: nil))
        _ = try session.start()
        #expect(try session.receive(Data(report(source: 0x35, commandSet: 0x01, command: 0x52, payload: []))) == [.ready])
    }

    @Test func lostKeyIsNoticed() throws {
        var station = FakeStation()
        let session = makeSession()
        _ = try converse(session, &station)
        let unreadable = Data(OuterFrame.encode(.packet, Bytes(repeating: 1, count: 32)))
        let readable = Data(station.seal(report(payload: [])))
        for _ in 0..<9 { #expect(try session.receive(unreadable).isEmpty) }
        _ = try session.receive(readable)
        for _ in 0..<9 { #expect(try session.receive(unreadable).isEmpty) }
        expectViolation { _ = try session.receive(unreadable) }
    }

    private func expectViolation(_ body: () throws -> Void) {
        do {
            try body()
            Issue.record("Expected an error")
        } catch SessionError.protocolViolation(let message) {
            #expect(!message.contains(testSerial) && !message.contains(testAccount))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
