import Foundation
import StationKit
import Testing
@testable import AnkerSolix

@Suite struct FrameTests {
    private let fixture = HandshakeFixture.plainECDH

    @Test(arguments: [1, 7, 20, 100])
    func readsPacketsCutIntoPieces(size: Int) throws {
        let session = try fixture.makeReadySession()
        let stream = [UInt8](hex: fixture.telemetry.joined())
        let events = try stride(from: 0, to: stream.count, by: size).flatMap {
            try session.receive(Data(stream[$0..<min($0 + size, stream.count)]))
        }
        #expect(events == [.reading(fixture.expected)])
    }

    @Test func readsPacketsJoinedTogether() throws {
        let session = try fixture.makeSession()
        let events = try session.receive(Data(hex: (fixture.received + fixture.telemetry).joined()))
        #expect(events.sent == Array(fixture.sent.dropFirst()))
        #expect(events.last == .reading(fixture.expected))
    }

    @Test(arguments: ["00112233", "ff", "ff09", "ff090000", "ff09ffff", "ff090a00030001080100"])
    func findsTheNextPacketAfterGarbage(garbage: String) throws {
        let session = try fixture.makeSession()
        #expect(try session.receive(Data(hex: garbage)).isEmpty)
        let events = try session.receive(Data(hex: fixture.received[0]))
        #expect(events.sent == [fixture.sent[1]])
    }

    @Test func skipsAPacketWithAnyDamagedByte() throws {
        let packet = [UInt8](hex: fixture.received[0])
        for index in packet.indices {
            var damaged = packet
            damaged[index] ^= 0x20
            var reader = Frame.Reader()
            #expect(reader.read(Data(damaged)).isEmpty)
        }
    }

    @Test func aLostFragmentDropsOnlyItsMessage() throws {
        let session = try fixture.makeReadySession()
        let (first, second) = (Data(hex: fixture.telemetry[0]), Data(hex: fixture.telemetry[1]))
        #expect(try session.receive(second).isEmpty)
        #expect(try session.receive(first).isEmpty)
        #expect(try session.receive(first).isEmpty)
        #expect(try session.receive(second) == [.reading(fixture.expected)])
    }

    @Test func damagedEncryptionIsReported() throws {
        let session = try fixture.makeReadySession()
        let frame = Frame(channel: 0x0f, message: 0x405, isEncrypted: true, payload: [1, 2, 3])
        #expect(throws: SessionError.self) { try session.receive(frame.encoded) }
    }

    /// Random bytes, and random contents inside valid packets, at every step of every handshake.
    @Test(arguments: HandshakeFixture.all)
    func survivesRandomBytes(_ fixture: HandshakeFixture) throws {
        var random = SplitMix64(state: 20_261_224)
        let messages: [UInt16] = [0x801, 0x803, 0x805, 0x821, 0x822, 0x823, 0x827, 0x829, 0x300, 0x402, 0x421, 0x840, 0x900]
        for step in 0...fixture.received.count {
            for _ in 0..<150 {
                let session = try fixture.makeSession()
                for reply in fixture.received.prefix(step) {
                    _ = try session.receive(Data(hex: reply))
                }
                for _ in 0..<4 {
                    let bytes = (0..<Int.random(in: 0...80, using: &random)).map { _ in UInt8.random(in: 0...255, using: &random) }
                    _ = try? session.receive(Data(bytes))
                    let packet = Frame(
                        channel: [0x01, 0x0f, 0x11].randomElement(using: &random)!,
                        message: messages.randomElement(using: &random)!,
                        isEncrypted: .random(using: &random), payload: bytes
                    )
                    _ = try? session.receive(packet.encoded)
                    var fragment = [UInt8](packet.encoded)
                    fragment[7] |= 0x80
                    fragment[fragment.count - 1] ^= 0x80
                    _ = try? session.receive(Data(fragment))
                }
            }
        }
    }

    @Test func everyModelSurvivesRandomTelemetry() {
        var random = SplitMix64(state: 1)
        for model in Model.catalogue {
            for _ in 0..<2_000 {
                let payload = (UInt8(0xa1)...0xd0).flatMap { tag in
                    let length = Int.random(in: 0...6, using: &random)
                    return [tag, UInt8(length)] + (0..<length).map { _ in UInt8.random(in: 0...255, using: &random) }
                }
                let reading = model.telemetry.reading(from: Parameters(payload))
                #expect(reading.ports.values.allSatisfy { $0 >= 0 })
                #expect(reading.battery.map { (0...100).contains($0) } ?? true)
            }
        }
    }
}

/// Makes a failure repeatable.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
