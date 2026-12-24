import Foundation
import StationKit
import Testing
@testable import EcoFlow

struct TelemetryTests {
    /// Every model, step by step, against what the original reports for the same packets.
    @Test(arguments: telemetryFixtures) func readsReportsLikeTheOriginal(_ fixture: TelemetryFixture) throws {
        let clock = TestClock()
        let session = makeSession(serial: fixture.serial, channel: DirectChannel(cipher: nil), clock: clock)
        _ = try session.start()
        var lastReport: Data?
        var silentSteps = 0
        for step in fixture.steps {
            var events: [SessionEvent] = []
            let expected: Reading
            switch step {
            case .receive(let packets, let reading):
                for packet in packets {
                    let new = try session.receive(Data(hex(packet)))
                    if !new.readings.isEmpty { lastReport = Data(hex(packet)) }
                    events += new
                }
                expected = reading
            case .settle(let reading):
                clock.advance(by: .seconds(10))
                events = try session.receive(try #require(lastReport))
                expected = reading
            }
            guard let actual = events.readings.last else {
                silentSteps += 1
                continue
            }
            #expect(actual.matches(expected), "\(actual) is not \(expected)")
        }
        // Only the heartbeat of an extra battery changes nothing and is not reported.
        #expect(silentSteps <= 1)
    }

    // MARK: Protobuf

    private func delta3Reading(_ messages: Bytes...) -> Reading {
        var decoder = ProtobufDecoder(map: .delta3())
        for message in messages { _ = decoder.merge(packet(message)) }
        return decoder.reading(isSettled: true)
    }

    private func packet(_ payload: Bytes) -> Packet { Packet(report(payload: payload), unmasking: true)! }

    private func float(_ number: Int, _ value: Float) -> Bytes {
        varint(UInt64(number << 3 | 5)) + (0..<4).map { UInt8(truncatingIfNeeded: value.bitPattern >> (8 * $0)) }
    }

    private func integer(_ number: Int, _ value: Int64) -> Bytes {
        varint(UInt64(number << 3)) + varint(UInt64(bitPattern: value))
    }

    private func varint(_ value: UInt64) -> Bytes {
        value < 0x80 ? [UInt8(value)] : [UInt8(value & 0x7F) | 0x80] + varint(value >> 7)
    }

    /// The original has no reading for this field, so there is no fixture for it.
    @Test func delta3ReportsItsActivity() {
        #expect(delta3Reading(integer(282, 0)).activity == .idle)
        #expect(delta3Reading(integer(282, 1)).activity == .discharging)
        #expect(delta3Reading(integer(282, 2)).activity == .charging)
        #expect(delta3Reading(integer(282, 3)).activity == nil)
    }

    @Test func implausibleValuesAreDropped() {
        #expect(delta3Reading(float(262, .nan), float(3, .infinity)) == Reading())
        #expect(delta3Reading(float(262, 50), float(262, .nan)).battery == 50)
        #expect(delta3Reading(float(262, 140)).battery == 100)
        #expect(delta3Reading(float(262, -3)).battery == 0)
        #expect(delta3Reading(float(3, .greatestFiniteMagnitude)).input?.isFinite == true)
        #expect(delta3Reading(integer(268, -1)).minutesToEmpty == nil)
        #expect(delta3Reading(integer(259, -12)).temperature == -12)
        #expect(delta3Reading(integer(259, 5000)).temperature == nil)
    }

    @Test func powerIsNeverNegative() {
        #expect(delta3Reading(float(3, -5), float(54, -5), float(368, 5)) == reading(input: 0, ports: [.acIn: 0, .acOut: 0]))
        #expect(delta3Reading(float(54, -0.0)).ports[.acIn]?.sign == .plus)
    }

    @Test func damagedMessageChangesNothing() {
        let message = float(262, 80) + float(3, 100)
        var decoder = ProtobufDecoder(map: .delta3())
        _ = decoder.merge(packet(float(262, 50)))
        for end in 1..<message.count where end != float(262, 80).count {
            let isAccepted = decoder.merge(packet(Bytes(message[..<end])))
            #expect(!isAccepted)
        }
        for tail: Bytes in [[0], [0x07], [0x0B], [0x0A, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01],
                            Bytes(repeating: 0xFF, count: 12)] {
            let isAccepted = decoder.merge(packet(message + tail))
            #expect(!isAccepted)
        }
        #expect(decoder.reading(isSettled: true) == reading(battery: 50))
    }

    @Test func outletListCanBePackedOrNot() {
        let packed = varint(972 << 3 | 2) + [10, 0x0A, 8, 0, 0, 0x80, 0x3F, 0, 0, 0, 0x40]
        let unpacked = varint(972 << 3 | 2) + [10, 0x0D, 0, 0, 0x80, 0x3F, 0x0D, 0, 0, 0, 0x40]
        for message in [packed, unpacked] {
            var decoder = ProtobufDecoder(map: .deltaProUltraX)
            _ = decoder.merge(packet(message))
            #expect(decoder.reading(isSettled: true).ports == [.acOut: 3])
        }
    }

    // MARK: Heartbeats

    /// The oldest models send the temperature as an unsigned byte, so frost looks like more than 200 °C.
    @Test func frostIsNotReportedAsHeat() throws {
        var decoder = HeartbeatDecoder(map: .delta2)
        var payload = Bytes(repeating: 0, count: 69)
        payload[43] = UInt8(bitPattern: -5)
        let bytes = report(source: 3, commandSet: 0x20, command: 0x32, payload: payload)
        let packet = try #require(Packet(bytes, unmasking: true))
        #expect(HeartbeatMap.delta2.kind(of: packet) == .mainBattery)
        _ = decoder.merge(packet)
        #expect(decoder.reading(isSettled: true).temperature == nil)
    }
}
