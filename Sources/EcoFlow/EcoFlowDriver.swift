import Foundation
import StationKit

public struct EcoFlowDriver: StationDriver {
    public let id = "ecoflow"
    public let brand = "EcoFlow"
    public let credential = Credential.accountID
    public let channels: [Channel] = []
    public init() {}
    public func identify(_ advertisement: Advertisement) -> Station? { nil }
    public func makeSession(for station: Station, credential: String?) -> any StationSession { fatalError("not implemented") }
}
