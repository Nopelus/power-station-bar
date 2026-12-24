import CoreBluetooth
import OSLog
import StationKit
import StationUI

/// `Radio` on top of CoreBluetooth. The central manager calls back on the main queue,
/// which is what makes the `@preconcurrency` conformances to its main-actor delegates correct.
@MainActor
final class CentralRadio: NSObject, Radio {
    var onEvent: (ConnectionMachine.Event) -> Void = { _ in }

    private struct Link {
        let peripheral: CBPeripheral
        let channels: [Channel]
        var servicesLeft = 0
        var output: CBCharacteristic?
    }

    private let log = Logger(category: "bluetooth")
    private var central: CBCentralManager?
    private var isWanted: (Advertisement) -> Bool = { _ in false }
    /// The stations of the current scan. CoreBluetooth does not keep the peripherals it finds alive.
    private var found: [String: CBPeripheral] = [:]
    private var link: Link?
    private var tracker = LinkTracker()
    private var fallback: Task<Void, Never>?

    func start() {
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func startScan(for isWanted: @escaping (Advertisement) -> Bool) {
        self.isWanted = isWanted
        found = [:]
        central?.scanForPeripherals(withServices: nil)
    }

    func stopScan() {
        if let central, central.state == .poweredOn { central.stopScan() }
    }

    func connect(to peripheralID: String, channels: [Channel]) {
        guard let peripheral = found[peripheralID] else {
            // Bluetooth was off for a moment, and everything found before is void.
            Task { onEvent(.disconnected(.couldNotConnect)) }
            return
        }
        link = Link(peripheral: peripheral, channels: channels)
        if tracker.open(peripheralID) { open(peripheral) } else { openLater(peripheral) }
    }

    private func open(_ peripheral: CBPeripheral) {
        fallback?.cancel()
        peripheral.delegate = self
        central?.connect(peripheral)
    }

    /// The end of the previous link opens the new one. The system may never report it, for example
    /// when that link was closed before it was up.
    private func openLater(_ peripheral: CBPeripheral) {
        fallback?.cancel()
        fallback = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self else { return }
            if tracker.stopWaiting(for: peripheral.identifier.uuidString) { open(peripheral) }
        }
    }

    func disconnect() {
        guard let peripheral = link?.peripheral else { return }
        link = nil
        tracker.close()
        fallback?.cancel()
        peripheral.delegate = nil
        if let central, central.state == .poweredOn { central.cancelPeripheralConnection(peripheral) }
    }

    func write(_ data: Data, acknowledged: Bool) {
        guard let link, let output = link.output else { return }
        link.peripheral.writeValue(data, for: output, type: acknowledged ? .withResponse : .withoutResponse)
    }

    /// The system reports that a link is over. Which one, the tracker knows.
    private func ended(_ peripheral: CBPeripheral, _ failure: ConnectionFailure, _ error: (any Error)?) {
        switch tracker.ended(peripheral.identifier.uuidString) {
        case .current:
            link = nil
            peripheral.delegate = nil
            fail(failure, error)
        case .previous(let canOpen):
            if canOpen { open(peripheral) }
        }
    }

    private func fail(_ failure: ConnectionFailure, _ error: (any Error)?) {
        if let error = error as NSError? {
            log.error("\(String(describing: failure), privacy: .public): \(error.domain, privacy: .public) \(error.code)")
        }
        onEvent(.disconnected(failure))
    }
}

extension CentralRadio: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let availability: BluetoothAvailability = switch central.state {
        case .poweredOn: .on
        case .poweredOff: .off
        case .unauthorized: .denied
        case .unsupported: .unsupported
        default: .unknown
        }
        if availability != .on {
            // Every peripheral and link is void now, and none of them will report its end.
            (found, link, tracker) = ([:], nil, LinkTracker())
            fallback?.cancel()
        }
        onEvent(.bluetooth(availability))
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData data: [String: Any],
        rssi: NSNumber
    ) {
        let peripheralID = peripheral.identifier.uuidString
        let services = data[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let advertisement = Advertisement(
            peripheralID: peripheralID,
            name: data[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
            manufacturerData: data[CBAdvertisementDataManufacturerDataKey] as? Data,
            serviceUUIDs: services.map(\.uuidString))
        guard isWanted(advertisement) else { return }
        found[peripheralID] = peripheral
        onEvent(.discovered(advertisement))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        if peripheral == link?.peripheral { peripheral.discoverServices(nil) }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        ended(peripheral, .couldNotConnect, error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        ended(peripheral, .connectionLost, error)
    }
}

extension CentralRadio: @preconcurrency CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard peripheral == link?.peripheral else { return }
        let services = peripheral.services ?? []
        guard !services.isEmpty else { return fail(.incompatible, error) }
        link?.servicesLeft = services.count
        for service in services { peripheral.discoverCharacteristics(nil, for: service) }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?
    ) {
        guard peripheral == link?.peripheral else { return }
        link?.servicesLeft -= 1
        // The best channel is known only when all services have answered.
        if link?.servicesLeft == 0 { subscribe(peripheral) }
    }

    private func subscribe(_ peripheral: CBPeripheral) {
        let services = (peripheral.services ?? []).map { $0.characteristics ?? [] }
        guard let link, let channel = Channel.preferred(from: link.channels, in: services.map { $0.map(\.uuid.uuidString) })
        else { return fail(.incompatible, nil) }

        let (notify, write) = (CBUUID(string: channel.notify), CBUUID(string: channel.write))
        for characteristics in services {
            guard let input = characteristics.first(where: { $0.uuid == notify }),
                  let output = characteristics.first(where: { $0.uuid == write }) else { continue }
            self.link?.output = output
            return peripheral.setNotifyValue(true, for: input)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?
    ) {
        guard peripheral == link?.peripheral else { return }
        if error == nil, characteristic.isNotifying { onEvent(.subscribed) } else { fail(.couldNotConnect, error) }
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        if peripheral == link?.peripheral, let error { fail(.connectionLost, error) }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        if peripheral == link?.peripheral, let value = characteristic.value { onEvent(.received(value)) }
    }
}
