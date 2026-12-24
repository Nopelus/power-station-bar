import Foundation
import StationKit
import StationUI

/// The Bluetooth operations the connection needs. What happens comes back through `onEvent`, never during a call.
@MainActor
protocol Radio: AnyObject {
    var onEvent: (ConnectionMachine.Event) -> Void { get set }

    /// Turns Bluetooth on for the app. The first time, macOS asks the person for permission.
    func start()
    func startScan()
    func stopScan()
    /// Connects and turns on notifications for the best of `channels`.
    func connect(to peripheralID: String, channels: [Channel])
    func disconnect()
    func write(_ data: Data, acknowledged: Bool)
}
