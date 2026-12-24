import Foundation
import StationKit

public struct AnkerSolixDriver: StationDriver {
    public let id = "anker-solix"
    public let brand = "Anker SOLIX"
    public let credential = Credential.none
    public let channels: [Channel] = []
    public init() {}
    public func identify(_ advertisement: Advertisement) -> Station? { nil }
    public func makeSession(for station: Station, credential: String?) -> any StationSession { fatalError("not implemented") }
}
