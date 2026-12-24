import Foundation
import StationKit
import Testing
@testable import AnkerSolix

@Suite struct IdentifyTests {
    private let driver = AnkerSolixDriver()
    private let service = "FF09"

    /// Records from the tests of SolixBLE with their addresses replaced.
    @Test(arguments: [
        ("0202000000000100b118444b393604", "C1000 Gen 2"),
        ("0202000000000100b119444b393604", "C1000 Gen 2"),
        ("0102000000000102b106373434", "F3800"),
        ("0102000000000102b11254323704", "F3800"),
        ("0102000000000102b103445a4204", "C800"),
    ])
    func recognisesTheProductType(record: String, model: String) {
        let station = driver.identify(.init(peripheralID: "peripheral", name: "a serial number", manufacturerData: Data(hex: "ffff" + record)))
        #expect(station == Station(driverID: "anker-solix", id: "020000000001", model: model, support: .untested))
    }

    @Test(arguments: [
        ("SOLIX C1000 Gen 2", "C1000 Gen 2"),
        ("SOLIX C1000 Plus", "C1000 Gen 2"),
        ("SOLIX C1000X Gen 2", "C1000 Gen 2"),
        ("Anker SOLIX C1000", "C1000"),
        ("Anker SOLIX C300", "C300"),
        ("Anker SOLIX C300X", "C300"),
        ("Anker SOLIX C300 DC", "C300 DC"),
        ("Anker SOLIX F3800", "F3800"),
        ("Anker SOLIX F3800 Plus", "F3800"),
    ])
    func recognisesTheName(name: String, model: String) throws {
        let station = try #require(driver.identify(.init(peripheralID: "peripheral", name: name, serviceUUIDs: [service])))
        #expect(station.model == model)
        #expect(station.id == "peripheral")
    }

    @Test func theAddressIdentifiesAStationKnownByName() throws {
        // The product type is not in the catalogue, the name is.
        let record = Data(hex: "ffff0102000000000102b1ff53424a04")
        #expect(driver.identify(.init(peripheralID: "peripheral", name: "Anker SOLIX C1000", manufacturerData: record))?.id == "020000000001")
    }

    @Test(arguments: ["0000FF09-0000-1000-8000-00805F9B34FB", "FF09", "ff09"])
    func acceptsBothFormsOfTheService(uuid: String) {
        #expect(driver.identify(.init(peripheralID: "peripheral", name: "Anker SOLIX C1000", serviceUUIDs: [uuid])) != nil)
    }

    @Test(arguments: ["1780", "2215", "00001780-0000-1000-8000-00805f9b34fb"])
    func leavesOtherTransportsAlone(uuid: String) {
        let record = Data(hex: "ffff0202000000000100b118444b393604")
        #expect(driver.identify(.init(peripheralID: "peripheral", manufacturerData: record, serviceUUIDs: [service, uuid])) == nil)
    }

    @Test(arguments: [
        "", "ff", "ffff", "ffff01", "ffff0102000000", "ffff0302000000000100b118444b393604",
        "ffff0202000000000100b118ffffffff04", "4c000202000000000100b118444b393604",
        "ffff0102000000000100b402514a4204", // a charger
    ])
    func ignoresOtherRecords(data: String) {
        #expect(driver.identify(.init(peripheralID: "peripheral", manufacturerData: Data(hex: data), serviceUUIDs: [service])) == nil)
    }

    @Test func ignoresOtherDevices() {
        #expect(driver.identify(.init(peripheralID: "peripheral")) == nil)
        #expect(driver.identify(.init(peripheralID: "peripheral", name: "Anker SOLIX C1000")) == nil)
        #expect(driver.identify(.init(peripheralID: "peripheral", name: "Solarbank 2 E1600 Pro", serviceUUIDs: [service])) == nil)
        #expect(driver.identify(.init(peripheralID: "peripheral", name: "Anker SOLIX C300X DC", serviceUUIDs: [service])) == nil)
    }

    /// The name is the key of a saved station, and a product type must lead to one model.
    @Test func theCatalogueHasNoDuplicates() {
        let models = Model.catalogue
        #expect(Set(models.map(\.name)).count == models.count)
        let types = models.flatMap(\.recognition.productTypes)
        #expect(Set(types).count == types.count)
    }
}
