import Foundation
import StationKit

/// Anker SOLIX portable power stations.
///
/// The protocol comes from SolixBLE by Harvey Lelliott and contributors (MIT licence),
/// https://github.com/flip-dots/SolixBLE
public struct AnkerSolixDriver: StationDriver {
    public let id = "anker-solix"
    public let brand = "Anker SOLIX"
    public let credential = Credential.none
    public let channels = [
        Channel(
            notify: "8c850003-0302-41c5-b46e-cf057c562025",
            write: "8c850002-0302-41c5-b46e-cf057c562025"
        ),
    ]

    private let openings = OpeningHistory()
    private let environment: Environment

    public init() {
        self.init(environment: .live)
    }

    init(environment: Environment) {
        self.environment = environment
    }

    public func identify(_ advertisement: Advertisement) -> Station? {
        let record = AnkerRecord(manufacturerData: advertisement.manufacturerData)
        guard AnkerRecord.isAnker(advertisement),
              let model = Model.matching(productType: record?.productType, name: advertisement.name)
        else { return nil }

        // The name does not tell two units of one model apart.
        let id = record?.address ?? advertisement.peripheralID
        if let opening = record?.opening {
            openings.advertised(opening, by: id)
        }
        return Station(driverID: self.id, id: id, model: model.name, support: .untested)
    }

    public func makeSession(for station: Station, credential: String?) -> any StationSession {
        guard let model = Model.named(station.model) else { return UnknownModelSession() }
        return SolixSession(model: model, stationID: station.id, openings: openings, environment: environment)
    }
}

/// Stands in for a station saved under a model name the catalogue no longer has.
private final class UnknownModelSession: StationSession {
    func start() throws -> [SessionEvent] {
        throw SessionError.protocolViolation("Unknown station model")
    }

    func receive(_ data: Data) throws -> [SessionEvent] { [] }
}
