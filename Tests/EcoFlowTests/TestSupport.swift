import Foundation
import StationKit
@testable import EcoFlow

let testAccount = "1234567890"
let testSerial = "P231TEST00000001"

// MARK: - Fixtures

struct TelemetryFixture: Sendable, CustomStringConvertible {
    enum Step: Sendable {
        /// These packets arrive, and then this is the state.
        case receive([String], Reading)
        /// Nothing arrives for long enough to treat silent modules as off.
        case settle(Reading)
    }

    let serial: String
    let steps: [Step]
    var description: String { serial }
}

struct TranscriptFixture: Sendable, CustomStringConvertible {
    enum Step: Sendable { case send(String), receive(String) }

    let name: String
    let serial: String
    let encryption: UInt8
    let steps: [Step]
    var description: String { name }
}

func reading(
    battery: Double? = nil, input: Double? = nil, output: Double? = nil, ports: [StationKit.Port: Double] = [:],
    activity: Reading.Activity? = nil, minutesToFull: Int? = nil, minutesToEmpty: Int? = nil,
    temperature: Double? = nil
) -> Reading {
    var reading = Reading()
    (reading.battery, reading.input, reading.output, reading.ports) = (battery, input, output, ports)
    (reading.activity, reading.minutesToFull, reading.minutesToEmpty) = (activity, minutesToFull, minutesToEmpty)
    reading.temperature = temperature
    return reading
}

extension Reading {
    /// Whether this is what the original reports. It rounds to two decimals and we do not, so sums of a few
    /// values need some slack. Where it reports no activity, we work one out, which has tests of its own.
    func matches(_ other: Reading) -> Bool {
        func close(_ a: Double?, _ b: Double?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return abs(a - b) < 0.05
        }
        return close(battery, other.battery) && close(input, other.input) && close(output, other.output)
            && close(temperature, other.temperature) && (other.activity == nil || activity == other.activity)
            && minutesToFull == other.minutesToFull && minutesToEmpty == other.minutesToEmpty
            && Set(ports.keys) == Set(other.ports.keys) && ports.allSatisfy { close($0.value, other.ports[$0.key]) }
    }
}

func hex(_ text: String) -> Bytes {
    var digits = text[...]
    var bytes: Bytes = []
    while !digits.isEmpty {
        bytes.append(UInt8(digits.prefix(2), radix: 16)!)
        digits = digits.dropFirst(2)
    }
    return bytes
}

// MARK: - Sessions

final class TestClock {
    private(set) var now = ContinuousClock.now
    func advance(by duration: Duration) { now += duration }
}

func makeSession(
    serial: String = testSerial, channel: any SecureChannel = SessionKeyChannel(), clock: TestClock = TestClock()
) -> EcoFlowSession {
    EcoFlowSession(model: ModelCatalogue.model(serial: serial)!, serial: serial, accountID: testAccount,
                   channel: channel, now: { clock.now })
}

extension [SessionEvent] {
    var sent: [Bytes] { compactMap { if case .send(let data) = $0 { Bytes(data) } else { nil } } }
    var readings: [Reading] { compactMap { if case .reading(let reading) = $0 { reading } else { nil } } }
}

/// The station's side of encryption type 7, written from the station's point of view.
struct FakeStation {
    private let keyPair = Secp160r1.KeyPair()
    private let random = Bytes(50..<66)
    private let seed: (UInt8, UInt8)
    private(set) var sessionCipher: BlockCipher?
    var signInReply: Bytes = [0]
    /// The packets the app has sent.
    private(set) var received: [Packet] = []

    init(seed: (UInt8, UInt8) = (3, 5)) { self.seed = seed }

    mutating func answer(_ frame: Bytes) -> [Bytes] {
        guard case .frame(let frame, _) = OuterFrame.scan(frame[...]) else { return [] }
        if frame.isCommand { return answerCommand(frame.body) }
        guard let packet = sessionCipher.flatMap({ Packet($0.decryptPKCS7(frame.body), unmasking: true) }) else { return [] }
        received.append(packet)
        switch packet.command {
        case 0x89: return [seal(reply(to: packet, payload: [0]))]
        case 0x86: return [seal(reply(to: packet, payload: signInReply))]
        default: return []
        }
    }

    func seal(_ packet: Bytes) -> Bytes {
        OuterFrame.encode(.packet, sessionCipher!.encryptPKCS7(packet))
    }

    private var peerKey: Bytes = []

    private mutating func answerCommand(_ body: Bytes) -> [Bytes] {
        if body[0] == 1 {
            peerKey = Bytes(body.dropFirst(2))
            return [OuterFrame.encode(.command, [1, 0, 0] + keyPair.publicKey)]
        }
        let secret = keyPair.sharedSecret(with: peerKey)!
        let exchange = BlockCipher(key: Bytes(secret.prefix(16)), iv: md5(secret))
        sessionCipher = SessionKeyChannel.sessionKey(random: random[...], seed: seed)
            .map { BlockCipher(key: $0, iv: exchange.iv) }
        return [OuterFrame.encode(.command, [2] + exchange.encryptPKCS7(random + [seed.0, seed.1]))]
    }

    private func reply(to packet: Packet, payload: Bytes) -> Bytes {
        report(source: packet.destination, commandSet: packet.commandSet, command: packet.command, payload: payload)
    }
}

/// A packet from the station. Only the app's own packets can be made with `Packet`.
func report(
    source: UInt8 = 0x02, commandSet: UInt8 = 0xFE, command: UInt8 = 0x15, payload: Bytes
) -> Bytes {
    var bytes = Bytes(Packet(version: 3, to: Packet.appAddress, commandSet: commandSet, command: command,
                             payload: payload).encoded().dropLast(2))
    bytes[12] = source
    return bytes + crc16(bytes).littleEndianBytes
}

/// Passes messages back and forth until both sides are silent. Returns what the app would see.
func converse(_ session: EcoFlowSession, _ station: inout FakeStation) throws -> [SessionEvent] {
    var events = try session.start()
    var pending = events.sent
    while !pending.isEmpty {
        for reply in station.answer(pending.removeFirst()) {
            let new = try session.receive(Data(reply))
            events += new
            pending += new.sent
        }
    }
    return events
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    /// SplitMix64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
        return z ^ z >> 31
    }
}
