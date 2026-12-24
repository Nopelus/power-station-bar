import Foundation
@testable import PowerStationBar
import StationKit
import StationUI
import Testing

@MainActor
@Suite struct StorageTests {
    private let folder = URL.temporaryDirectory.appending(path: "PowerStationBarTests-\(UUID().uuidString)")
    private let station = Candidate.ID(driverID: "ecoflow", stationID: "SECRET0001")
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(_ battery: Double) -> Reading {
        var reading = Reading()
        (reading.battery, reading.input) = (battery, 100)
        return reading
    }

    private var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
    }

    /// What another launch of the app would see.
    private var savedPoints: Int { files.first.map { History(contentsOf: $0).points.count } ?? 0 }

    @Test func savesOnlyFromTimeToTime() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(folder: folder)
        for minute in 0..<5 { store.add(reading(60), of: station, at: start + Double(minute) * 60) }
        #expect(savedPoints == 1)
        store.add(reading(60), of: station, at: start + 300)
        #expect(savedPoints == 6)
        store.add(reading(60), of: station, at: start + 360)
        #expect(savedPoints == 6)
        store.save()
        #expect(savedPoints == 7)
    }

    @Test func keepsSavingAfterTheClockWasMovedBack() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(folder: folder)
        store.add(reading(60), of: station, at: start)
        store.add(reading(40), of: station, at: start - 7200)
        #expect(files.first.map { History(contentsOf: $0).points.last?.battery } == 40)
    }

    @Test func comesBackAfterARestart() {
        defer { try? FileManager.default.removeItem(at: folder) }
        HistoryStore(folder: folder).add(reading(60), of: station, at: start)
        let store = HistoryStore(folder: folder)
        store.add(nil, of: station, at: nil)
        #expect(store.history.points.map(\.battery) == [60])
    }

    @Test func keepsStationsApartAndTheirSerialNumbersOut() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(folder: folder)
        store.add(reading(60), of: station, at: start)
        store.add(reading(30), of: Candidate.ID(driverID: "ecoflow", stationID: "SECRET0002"), at: start)
        #expect(store.history.points.map(\.battery) == [30])
        #expect(files.count == 2)
        #expect(!files.contains { $0.lastPathComponent.contains("SECRET") })
    }

    @Test func remembersSettings() throws {
        let suite = "PowerStationBarTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = Settings(defaults: defaults)
        #expect(settings.station == nil)
        #expect(settings.menuBarStyle == .percentAndPower)
        #expect(!settings.warnsAboutLowBattery)

        (settings.station, settings.menuBarStyle, settings.warnsAboutLowBattery) = (station, .battery, true)
        let again = Settings(defaults: defaults)
        #expect(again.station == station)
        #expect(again.menuBarStyle == .battery)
        #expect(again.warnsAboutLowBattery)
    }
}
