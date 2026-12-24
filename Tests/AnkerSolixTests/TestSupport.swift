import Foundation
import StationKit
import Testing
@testable import AnkerSolix

/// Decrypted telemetry and what SolixBLE reads from it.
struct TelemetryFixture: CustomTestStringConvertible {
    let name: String
    let model: String
    let payload: [UInt8]
    let expected: Reading

    var testDescription: String { name }

    init(
        _ name: String, model: String, payload: String,
        battery: Double?, input: Double?, output: Double?, ports: [StationKit.Port: Double],
        activity: Reading.Activity?, minutesToFull: Int?, minutesToEmpty: Int?, temperature: Double?
    ) {
        self.name = name
        self.model = model
        self.payload = [UInt8](hex: payload)
        var reading = Reading()
        (reading.battery, reading.input, reading.output, reading.ports) = (battery, input, output, ports)
        (reading.activity, reading.minutesToFull, reading.minutesToEmpty) = (activity, minutesToFull, minutesToEmpty)
        reading.temperature = temperature
        expected = reading
    }
}

/// A connection as SolixBLE runs it: what it sent, what the station answered, then one update.
struct HandshakeFixture: CustomTestStringConvertible {
    let model: String
    let opening: Opening
    let time: TimeInterval
    let privateKey: String
    let sent: [String]
    let received: [String]
    let telemetry: [String]

    var testDescription: String { "\(model), \(opening)" }

    static let all = [plainECDH, encryptedECDH, plainAES, encryptedAES]

    var station: Station { .test(model) }

    /// A driver whose clock, time zone and key are those of the recording.
    func makeDriver() -> AnkerSolixDriver {
        let (time, privateKey) = (time, [UInt8](hex: privateKey))
        return AnkerSolixDriver(environment: Environment(
            now: { Date(timeIntervalSince1970: time) },
            timeZone: { TimeZone(identifier: "Europe/London")! },
            makePrivateKey: { privateKey }
        ))
    }

    /// A started session that uses the opening of the recording.
    func makeSession() throws -> any StationSession {
        let driver = makeDriver()
        if opening == .encrypted {
            _ = try driver.makeSession(for: station, credential: nil).start()
        }
        let session = driver.makeSession(for: station, credential: nil)
        _ = try session.start()
        return session
    }

    /// A session that has gone through the whole handshake.
    func makeReadySession() throws -> any StationSession {
        let session = try makeSession()
        for reply in received {
            _ = try session.receive(Data(hex: reply))
        }
        return session
    }

    /// The reading in `telemetry`, which is a copy of the named telemetry fixture.
    var expected: Reading {
        let name = switch model {
        case "C1000": "c1000_ac_load"
        case "C1000 Gen 2": "c1000g2_dc_on"
        default: "f3800_plus_discharging_ac_dc_usb_a_loads"
        }
        return TelemetryFixture.all.first { $0.name == name }!.expected
    }
}

extension Station {
    static func test(_ model: String) -> Station {
        Station(driverID: "anker-solix", id: "test", model: model, support: .untested)
    }
}

extension [SessionEvent] {
    /// The packets sent, in hex.
    var sent: [String] {
        compactMap { if case let .send(data) = $0 { data.hex } else { nil } }
    }

    var readings: [Reading] {
        compactMap { if case let .reading(reading) = $0 { reading } else { nil } }
    }
}

extension [UInt8] {
    init(hex: String) {
        let digits = Array<Character>(hex)
        self = stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0..<$0 + 2]), radix: 16)! }
    }
}

extension Data {
    init(hex: String) {
        self.init([UInt8](hex: hex))
    }

    var hex: String {
        map { String(format: "%02x", $0) }.joined()
    }
}
