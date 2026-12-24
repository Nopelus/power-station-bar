// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.
import StationKit

/// EcoFlow power stations over Bluetooth.
public struct EcoFlowDriver: StationDriver {
    public let id = "ecoflow"
    public let brand = "EcoFlow"
    public let credential = Credential.accountID
    public let channels = [
        Channel(notify: "00000003-0000-1000-8000-00805F9B34FB", write: "00000002-0000-1000-8000-00805F9B34FB"),
        Channel(notify: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E", write: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"),
    ]

    public init() {}

    public func identify(_ advertisement: Advertisement) -> Station? {
        guard let identity = advertisement.manufacturerData.flatMap(StationIdentity.init(manufacturerData:)),
              let model = ModelCatalogue.model(serial: identity.serial)
        else { return nil }
        return Station(
            driverID: id, id: identity.serial, model: model.name, support: model.support,
            connectionHint: identity.connectionHint)
    }

    public func makeSession(for station: Station, credential: String?) -> any StationSession {
        guard let identity = StationIdentity(station: station),
              let model = ModelCatalogue.model(serial: identity.serial)
        else {
            return UnavailableSession(reason: "This station is not supported")
        }
        guard let credential else { return UnavailableSession(reason: "An account ID is required") }
        return EcoFlowSession(
            model: model, serial: identity.serial, accountID: credential,
            channel: identity.encryption.makeChannel(serial: identity.serial))
    }
}
