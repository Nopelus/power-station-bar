import Foundation

/// Support for one brand. A driver is pure logic: bytes in, bytes and readings out.
/// The app owns Bluetooth, so a driver can be tested without a station.
public protocol StationDriver: Sendable {
    /// Stable identifier used in storage, for example "ecoflow".
    var id: String { get }
    var brand: String { get }
    var credential: Credential { get }
    /// Notify and write characteristics, in order of preference.
    var channels: [Channel] { get }

    /// Returns the station behind an advertisement, or nil when it belongs to someone else.
    func identify(_ advertisement: Advertisement) -> Station?
    /// `credential` is nil only when the driver asks for `.none`.
    func makeSession(for station: Station, credential: String?) -> any StationSession
}

/// What the owner has to provide before a station will talk.
public enum Credential: Sendable, Equatable {
    case none
    /// The numeric ID of the owner's account with the brand.
    case accountID
}

public struct Channel: Sendable, Equatable {
    public let notify: String
    public let write: String

    public init(notify: String, write: String) {
        (self.notify, self.write) = (notify, write)
    }
}

public struct Advertisement: Sendable {
    /// Identifies the sender on this Mac only. For stations that broadcast nothing unique of their own.
    public let peripheralID: String
    public let name: String?
    /// Includes the two-byte company identifier, as CoreBluetooth reports it.
    public let manufacturerData: Data?
    public let serviceUUIDs: [String]

    public init(peripheralID: String, name: String? = nil, manufacturerData: Data? = nil, serviceUUIDs: [String] = []) {
        self.peripheralID = peripheralID
        (self.name, self.manufacturerData, self.serviceUUIDs) = (name, manufacturerData, serviceUUIDs)
    }
}

public struct Station: Hashable, Sendable {
    /// How sure we are that the driver reads this model correctly.
    public enum Support: String, Sendable {
        /// Checked against a real station.
        case verified
        /// Ported and tested with generated data, never seen on real hardware.
        case untested
    }

    public let driverID: String
    /// Unique per unit, for example the serial number. Private: never log it in full.
    public let id: String
    public let model: String
    public let support: Support
    /// Anything else from the advertisement that the driver needs to connect. Means nothing to the app.
    public let connectionHint: String?

    public init(driverID: String, id: String, model: String, support: Support, connectionHint: String? = nil) {
        (self.driverID, self.id, self.model, self.support) = (driverID, id, model, support)
        self.connectionHint = connectionHint
    }
}

/// One connection to one station, from the first byte to the last.
public protocol StationSession: AnyObject {
    /// Whether the station confirms every write.
    var acknowledgesWrites: Bool { get }
    /// Time between `poll()` calls, or nil when the station reports on its own.
    var pollInterval: TimeInterval? { get }
    /// Called once, when notifications are on.
    func start() throws -> [SessionEvent]
    /// Called for every notification. The data can hold a part of a message or several of them.
    func receive(_ data: Data) throws -> [SessionEvent]
    func poll() throws -> [SessionEvent]
}

extension StationSession {
    public var acknowledgesWrites: Bool { true }
    public var pollInterval: TimeInterval? { nil }
    public func poll() throws -> [SessionEvent] { [] }
}

public enum SessionEvent: Equatable, Sendable {
    /// Write these bytes to the station.
    case send(Data)
    /// The station waits for its owner to press a button on it. The handshake deadline should be extended.
    case confirmationNeeded
    /// The handshake is over and the station accepted us.
    case ready
    /// The full merged state, not a difference.
    case reading(Reading)
}

public enum SessionError: Error, Equatable, Sendable {
    /// The station belongs to another account. Retrying will not help.
    case wrongAccount
    /// The station refused the connection. Carries the code it returned.
    case refused(code: Int)
    /// The data makes no sense. Reconnecting may help.
    case protocolViolation(String)
}
