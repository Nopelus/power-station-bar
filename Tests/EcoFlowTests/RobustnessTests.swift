import Foundation
import StationKit
import Testing
@testable import EcoFlow

/// Whatever arrives, a session may throw a `SessionError` but must not crash.
struct RobustnessTests {
    private func randomBytes(_ count: Int, using generator: inout SeededGenerator) -> Bytes {
        (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    /// Returns false when the session gave up, which it is free to do.
    private func feed(_ bytes: Bytes, to session: EcoFlowSession) -> Bool {
        do {
            for case .reading(let reading) in try session.receive(Data(bytes)) { expectSane(reading) }
            return true
        } catch {
            #expect(error is SessionError)
            return false
        }
    }

    private func expectSane(_ reading: Reading) {
        let watts = [reading.input, reading.output].compactMap { $0 } + reading.ports.values
        #expect(watts.allSatisfy { $0.isFinite && $0 >= 0 })
        #expect(reading.battery.map { (0...100).contains($0) } ?? true)
        #expect([reading.minutesToFull, reading.minutesToEmpty].allSatisfy { ($0 ?? 0) >= 0 })
        #expect(reading.temperature?.isFinite ?? true)
    }

    @Test(arguments: [Encryption.none, .serialKey, .sessionKey]) func randomBytes(encryption: Encryption) throws {
        var generator = SeededGenerator(state: 1)
        for _ in 0..<20 {
            let session = makeSession(channel: encryption.makeChannel(serial: testSerial))
            _ = try session.start()
            for _ in 0..<50 {
                // Start with a real prefix half of the time to get past the first check.
                let prefix: Bytes = Bool.random(using: &generator) ? (encryption == .sessionKey ? [0x5A, 0x5A] : [0xAA, 3]) : []
                let count = Int.random(in: 0...80, using: &generator)
                guard feed(prefix + randomBytes(count, using: &generator), to: session) else { break }
            }
        }
    }

    /// Random reports in valid packets reach the decoders of every family.
    @Test(arguments: ModelCatalogue.models.map { $0.serialPrefixes[0] }) func randomReports(prefix: String) throws {
        var generator = SeededGenerator(state: 2)
        let session = makeSession(serial: prefix + "TEST00000001", channel: DirectChannel(cipher: nil))
        _ = try session.start()
        let routes: [(UInt8, UInt8, UInt8)] = [
            (2, 0xFE, 0x15), (2, 2, 1), (2, 0x20, 2), (3, 0x20, 2), (3, 0x20, 0x32), (4, 0x20, 2), (5, 0x20, 2), (7, 0x20, 2),
        ]
        for _ in 0..<400 {
            let route = routes.randomElement(using: &generator)!
            let payload = randomBytes(Int.random(in: 0...160, using: &generator), using: &generator)
            #expect(feed(report(source: route.0, commandSet: route.1, command: route.2, payload: payload), to: session))
        }
    }

    @Test func damagedHandshake() throws {
        var generator = SeededGenerator(state: 3)
        for _ in 0..<15 {
            var station = FakeStation()
            let session = makeSession()
            var pending = try session.start().sent
            conversation: while !pending.isEmpty {
                for var reply in station.answer(pending.removeFirst()) {
                    // Repair the checksum, so that the damage gets through to the handshake.
                    if Int.random(in: 0..<3, using: &generator) == 0 {
                        reply[Int.random(in: 6..<(reply.count - 2), using: &generator)] ^= 1 << UInt8.random(in: 0..<8, using: &generator)
                        reply = reply.dropLast(2) + crc16(reply.dropLast(2)).littleEndianBytes
                    }
                    do { pending += try session.receive(Data(reply)).sent } catch {
                        #expect(error is SessionError)
                        break conversation
                    }
                }
            }
        }
    }
}
