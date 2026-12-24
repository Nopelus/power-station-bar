import Foundation
import StationKit

/// Where the app is on the way from nothing to live readings.
public enum ConnectionState: Equatable, Sendable {
    /// The system has not told us yet whether Bluetooth is on.
    case starting
    case bluetoothOff
    case bluetoothDenied
    case bluetoothUnsupported
    /// Looking for the station the person picked before.
    case searching
    /// Looking for stations until the person picks one, or confirms the only one.
    case choosing
    /// Reading the account ID. macOS may show a prompt that waits for the person.
    case readingCredential
    /// macOS or the person refused access to the saved account ID.
    case credentialUnavailable
    case needsCredential
    case connecting
    /// The station waits for its owner to press a button on it.
    case confirming
    case live
    case paused(until: Date)
    case wrongAccount
    /// Waiting before the next attempt.
    case retrying(ConnectionFailure)
}

public enum ConnectionFailure: Error, Equatable, Sendable {
    case couldNotConnect
    /// The station has no channel that the driver knows.
    case incompatible
    case noResponse
    case connectionLost
    case refused(code: Int)
    case unexpectedData
    case noNewData
}

public enum BluetoothAvailability: Sendable {
    case unknown, unsupported, denied, off, on
}

/// A station in range.
public struct Candidate: Equatable, Sendable, Identifiable {
    /// Names a station among all brands, because two of them could use the same ID.
    public struct ID: Hashable, Sendable {
        public let driverID: String
        public let stationID: String

        public init(driverID: String, stationID: String) { (self.driverID, self.stationID) = (driverID, stationID) }
    }

    /// The Bluetooth device behind the station, as in `Advertisement.peripheralID`.
    public let peripheralID: String
    public let station: Station
    public let brand: String

    public var id: ID { ID(driverID: station.driverID, stationID: station.id) }

    public init(peripheralID: String, station: Station, brand: String) {
        (self.peripheralID, self.station, self.brand) = (peripheralID, station, brand)
    }
}
