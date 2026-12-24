/// Tells the end of an old Bluetooth link from the end of a new one to the same device.
///
/// The system reports the end of a closed link a moment later. A link opened in the meantime would take
/// that report for its own, so it has to wait.
public struct LinkTracker: Sendable {
    public enum Ending: Equatable, Sendable {
        /// The link in use has ended.
        case current
        /// A closed link has ended. `canOpen` is true when the next link to the same device was waiting for that.
        case previous(canOpen: Bool)
    }

    private var current: String?
    private var closing: Set<String> = []

    public init() {}

    /// Returns false when the link has to wait for the previous one to end.
    public mutating func open(_ peripheralID: String) -> Bool {
        current = peripheralID
        return !closing.contains(peripheralID)
    }

    public mutating func close() {
        if let current { closing.insert(current) }
        current = nil
    }

    public mutating func ended(_ peripheralID: String) -> Ending {
        if closing.remove(peripheralID) == nil, current == peripheralID {
            current = nil
            return .current
        }
        return .previous(canOpen: current == peripheralID)
    }

    /// For when the system never reports the end. Returns true when the waiting link should open now.
    public mutating func stopWaiting(for peripheralID: String) -> Bool {
        closing.remove(peripheralID) != nil && current == peripheralID
    }
}
