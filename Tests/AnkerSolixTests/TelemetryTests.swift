import Foundation
import StationKit
import Testing
@testable import AnkerSolix

@Suite struct TelemetryTests {
    @Test(arguments: TelemetryFixture.all)
    func matchesTheOriginal(_ fixture: TelemetryFixture) throws {
        let model = try #require(Model.named(fixture.model))
        #expect(model.telemetry.reading(from: Parameters(fixture.payload)) == fixture.expected)
    }

    @Test func everyModelHasAFixture() {
        #expect(Set(TelemetryFixture.all.map(\.model)) == Set(Model.catalogue.map(\.name)))
    }

    /// Sends a clear update, which SolixBLE has seen on some firmware.
    private func update(_ session: any StationSession, _ payload: String, message: UInt16 = 0x405) throws -> [Reading] {
        let frame = Frame(channel: 0x0f, message: message, isEncrypted: false, payload: [UInt8](hex: payload))
        return try session.receive(frame.encoded).readings
    }

    @Test func mergesPartialUpdates() throws {
        let session = try HandshakeFixture.plainECDH.makeReadySession()
        var expected = Reading()
        expected.battery = 80
        #expect(try update(session, "c1020150") == [expected])

        expected.output = 300
        #expect(try update(session, "b003022c01") == [expected])

        expected.input = 0
        expected.activity = .discharging
        expected.battery = 79
        #expect(try update(session, "af03020000c102014f") == [expected])
    }

    @Test func ignoresMessagesThatHoldNoReadings() throws {
        let session = try HandshakeFixture.plainECDH.makeReadySession()
        #expect(try update(session, "c1020150", message: 0x84a).isEmpty)
        #expect(try update(session, "00", message: 0x840).isEmpty)
    }

    @Test func ignoresReadingsBeforeTheHandshakeEnds() throws {
        let session = try HandshakeFixture.plainECDH.makeSession()
        #expect(try update(session, "c1020150").isEmpty)
    }

    @Test func unknownValuesStayUnknown() throws {
        let c300 = Model.c300.telemetry
        // Charge above 100 %, all ones for input and time, a status without a meaning.
        let reading = c300.reading(from: Parameters([UInt8](hex: "bb020165ad0302ffffa40302ffffba020107")))
        #expect(reading == Reading())
        // A value cut short is not a smaller value.
        #expect(Model.c1000Gen2.telemetry.reading(from: Parameters([UInt8](hex: "a603042c01"))).output == 300)
        #expect(Model.c1000Gen2.telemetry.reading(from: Parameters([UInt8](hex: "a602042c"))).output == nil)
    }

    @Test func withoutASourceTheOutputTellsDischargingFromIdle() {
        let f3800 = Model.f3800.telemetry
        #expect(f3800.reading(from: Parameters([UInt8](hex: "bd020100b203020000"))).activity == .idle)
        #expect(f3800.reading(from: Parameters([UInt8](hex: "bd020100b203020100"))).activity == .discharging)
        #expect(f3800.reading(from: Parameters([UInt8](hex: "bd020100"))).activity == nil)
    }

    /// A socket moves from output to input when its status changes, and counts towards the sum of inputs.
    @Test func usbPowerFollowsItsDirection() {
        let gen2 = Model.c1000Gen2.telemetry
        // 40 W from the wall and nothing from the sun, then one socket. The others are off.
        let rest = "a6050400002800a80404000000ab0404000000ac0404000000ae0404000000"
        let powering = gen2.reading(from: Parameters([UInt8](hex: rest + "aa0404013c00")))
        #expect(powering.ports == [.acIn: 40, .solarIn: 0, .usbIn: 0, .usbOut: 60])
        #expect(powering.input == 40)
        let charging = gen2.reading(from: Parameters([UInt8](hex: rest + "aa0404023c00")))
        #expect(charging.ports == [.acIn: 40, .solarIn: 0, .usbIn: 60, .usbOut: 0])
        #expect(charging.input == 100)
    }

    @Test func aSumOfInputsWaitsForAllOfThem() {
        let reading = Model.c1000Gen2.telemetry.reading(from: Parameters([UInt8](hex: "a80404012800")))
        #expect(reading.ports == [.solarIn: 40])
        #expect(reading.input == nil)
    }
}
