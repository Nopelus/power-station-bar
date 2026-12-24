import Foundation
import StationKit
import Testing
@testable import EcoFlow

struct CatalogueTests {
    private let prefixes = ModelCatalogue.models.flatMap(\.serialPrefixes)

    @Test func noPrefixHidesAnother() {
        for (index, prefix) in prefixes.enumerated() {
            #expect(!prefixes[(index + 1)...].contains { $0.hasPrefix(prefix) || prefix.hasPrefix($0) })
        }
    }

    /// We support only what the original supports, under the same names. The original adds the capacity to some.
    @Test func modelsAreThoseOfTheOriginal() {
        #expect(Set(prefixes) == Set(originalModels.keys))
        for (prefix, name) in originalModels {
            let model = ModelCatalogue.model(serial: prefix + "TEST")
            #expect(model.map { name.uppercased().hasPrefix($0.name.uppercased()) } == true)
        }
    }

    @Test func onlyTheTestedModelIsVerified() {
        #expect(ModelCatalogue.models.filter { $0.support == .verified }.map(\.name) == ["DELTA 3"])
    }

    @Test func everyPrefixHasATelemetryFixture() {
        #expect(prefixes.allSatisfy { prefix in telemetryFixtures.contains { $0.serial.hasPrefix(prefix) } })
    }
}

struct DriverTests {
    private let driver = EcoFlowDriver()

    /// - Parameter flags: the capability flags, or nil to end the data before them.
    private func advertisement(serial: String = testSerial, company: Bytes = [0xB5, 0xB5], flags: UInt8? = 0x38) -> Advertisement {
        let serial = Bytes(serial.utf8) + Bytes(repeating: 0, count: 16 - serial.utf8.count)
        return Advertisement(peripheralID: "test", manufacturerData: Data(
            company + [0x13] + serial + [0, 50, 0, 0, 0] + (flags.map { [$0, 0, 0] } ?? [])))
    }

    @Test func recognisesAStation() throws {
        let station = try #require(driver.identify(advertisement()))
        #expect(station == Station(driverID: "ecoflow", id: testSerial, model: "DELTA 3", support: .verified, connectionHint: "7"))
        #expect(driver.identify(advertisement(flags: nil)) == station)
        #expect(driver.identify(advertisement(serial: "R601TEST00000001"))?.support == .untested)
    }

    @Test func ignoresEverythingElse() {
        #expect(driver.identify(Advertisement(peripheralID: "test")) == nil)
        #expect(driver.identify(Advertisement(peripheralID: "test", manufacturerData: Data())) == nil)
        #expect(driver.identify(advertisement(company: [0x4C, 0x00])) == nil)
        #expect(driver.identify(advertisement(serial: "HD31TEST00000001")) == nil)
        #expect(driver.identify(advertisement(serial: "")) == nil)
        #expect(driver.identify(advertisement(serial: "P231\nTEST")) == nil)
        #expect(driver.identify(advertisement(flags: 3 << 3)) == nil)
        let whole = advertisement().manufacturerData!
        for length in 0..<19 { #expect(driver.identify(Advertisement(peripheralID: "test", manufacturerData: whole.prefix(length))) == nil) }
    }

    @Test func stationCarriesTheEncryption() throws {
        for encryption in [Encryption.none, .serialKey, .sessionKey] {
            let station = try #require(driver.identify(advertisement(flags: encryption.rawValue << 3)))
            #expect(station.id == testSerial)
            #expect(StationIdentity(station: station) == StationIdentity(serial: testSerial, encryption: encryption))
            let session = driver.makeSession(for: station, credential: testAccount)
            #expect(session.acknowledgesWrites == (encryption == .sessionKey))
            #expect(try session.start().sent.count == (encryption == .sessionKey ? 1 : 2))
        }
    }

    @Test(arguments: [("", "7"), ("HD31TEST", "7"), (testSerial, nil), (testSerial, "9"), (testSerial, "x")])
    func unusableStationFailsAtStart(id: String, hint: String?) {
        let station = Station(driverID: "ecoflow", id: id, model: "DELTA 3", support: .verified, connectionHint: hint)
        #expect(throws: SessionError.self) { try driver.makeSession(for: station, credential: testAccount).start() }
    }

    @Test func missingAccountFailsAtStart() throws {
        let station = try #require(driver.identify(advertisement()))
        #expect(throws: SessionError.self) { try driver.makeSession(for: station, credential: nil).start() }
    }
}
