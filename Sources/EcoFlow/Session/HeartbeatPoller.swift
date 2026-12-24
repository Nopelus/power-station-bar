// Ported to Swift from ha-ef-ble (https://github.com/rabits/ha-ef-ble), Apache License 2.0, and changed. See NOTICE.

/// Gets telemetry out of the DELTA Pro, which stays silent until it is asked for each heartbeat.
///
/// The station announces its battery kits, we ask it to wake up, it reports that it is awake, we confirm,
/// and then request the heartbeats one by one. None of these commands changes a setting.
struct HeartbeatPoller {
    /// Between two requests, as in the original implementation.
    static let interval = 0.35

    private static let batteryModule: UInt8 = 0x03
    private static let kitReport = Route(source: batteryModule, commandSet: 0x03, command: 0x0E)
    private static let wakeReport = Route(source: batteryModule, commandSet: 0x32, command: 0x05)
    /// Module address and command of each heartbeat. All belong to command set 0x20.
    private static let heartbeats: [(module: UInt8, command: UInt8)] = [
        (0x02, 0x02), (0x05, 0x02), (0x04, 0x02), (0x03, 0x02), (0x03, 0x32),
    ]

    let packetVersion: UInt8
    private var askedToWake = false
    private var isAwake = false
    private var next = 0

    init(packetVersion: UInt8) { self.packetVersion = packetVersion }

    mutating func reply(to packet: Packet) -> Packet? {
        switch packet.route {
        case Self.kitReport where !askedToWake:
            askedToWake = true
            return Packet(version: packetVersion, to: 0x03, commandSet: 0x32, command: 0x05, payload: [1])
        case Self.wakeReport where !isAwake:
            isAwake = true
            return Packet(version: packetVersion, to: 0x32, commandSet: 0x33, command: 0x01, payload: [1])
        default:
            return nil
        }
    }

    mutating func nextRequest() -> Packet? {
        guard isAwake else { return nil }
        let heartbeat = Self.heartbeats[next]
        next = (next + 1) % Self.heartbeats.count
        return Packet(version: packetVersion, to: heartbeat.module, commandSet: 0x20,
                      command: heartbeat.command, payload: [0])
    }
}
