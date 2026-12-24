import CryptoKit
import Foundation
import OSLog
import StationKit
import StationUI

/// The history of the station on screen, one file per station.
@MainActor
final class HistoryStore {
    private(set) var history = History()

    private let folder: URL
    private let logger = Logger(category: "history")
    private var station: Candidate.ID?
    private var lastSample: Date?

    init(folder: URL) { self.folder = folder }

    /// Switches to another station when needed. Every reading counts once, whenever this is called.
    func add(_ reading: Reading?, of station: Candidate.ID, at time: Date?) {
        if station != self.station {
            save()
            self.station = station
            history = History(contentsOf: file(station))
        }
        guard let reading, let time, time != lastSample else { return }
        lastSample = time
        if history.add(reading, at: time) { save() }
    }

    func save() {
        guard let station, !history.points.isEmpty else { return }
        do { try history.write(to: file(station)) } catch {
            logger.error("save: \(error.localizedDescription, privacy: .private)")
        }
    }

    /// Named by a hash, because station IDs are serial numbers.
    private func file(_ station: Candidate.ID) -> URL {
        let hash = SHA256.hash(data: Data("\(station.driverID)/\(station.stationID)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: "\(hash).json")
    }
}
