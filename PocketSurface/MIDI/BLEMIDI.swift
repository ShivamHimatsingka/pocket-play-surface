import CoreBluetooth
import Foundation

/// Bluetooth LE MIDI peripheral (the standard "BLE-MIDI" GATT service). The Mac connects to it from
/// Audio MIDI Setup → MIDI Studio → Bluetooth, and it then shows up as a normal MIDI source.
final class BLEMIDIPeripheral: NSObject, CBPeripheralManagerDelegate {
    static let serviceUUID = CBUUID(string: "03B80E5A-EDE8-4B33-A751-6CE34EC4C700")
    static let characteristicUUID = CBUUID(string: "7772E5DB-3868-4112-A1A9-F2669D106BF3")

    /// (status text, number of connected Macs). Called on a background queue.
    var onChange: ((String, Int) -> Void)?

    private let queue = DispatchQueue(label: "pocketsurface.ble", qos: .userInteractive)
    private var manager: CBPeripheralManager?
    private var characteristic: CBMutableCharacteristic?
    private var centrals: [CBCentral] = []
    private var pending: [Data] = []
    private var wantAdvertising = false
    private let epoch = DispatchTime.now().uptimeNanoseconds

    // MARK: Control

    func start() {
        queue.async {
            self.wantAdvertising = true
            if self.manager == nil {
                self.manager = CBPeripheralManager(delegate: self, queue: self.queue)
            } else {
                self.beginAdvertisingIfReady()
            }
            self.report()
        }
    }

    func stop() {
        queue.async {
            self.wantAdvertising = false
            self.manager?.stopAdvertising()
            self.pending.removeAll()
            self.report()
        }
    }

    // MARK: Sending

    /// Each message is a complete MIDI message (status + data bytes), e.g. [0x90, 60, 100].
    func send(messages: [[UInt8]]) {
        queue.async {
            // Don't wait for a "subscribed" callback: iOS restores the subscription of an already-paired
            // Mac without raising one, so `centrals` can be empty while the Mac is listening.
            guard self.characteristic != nil, self.manager?.state == .poweredOn else { return }
            let ms = UInt16(truncatingIfNeeded: (DispatchTime.now().uptimeNanoseconds &- self.epoch) / 1_000_000) & 0x1FFF
            let limit = max(20, self.centrals.map { $0.maximumUpdateValueLength }.min() ?? 20)

            var packet: [UInt8] = [0x80 | UInt8((ms >> 7) & 0x3F)]
            for m in messages {
                let chunk: [UInt8] = [0x80 | UInt8(ms & 0x7F)] + m
                if packet.count + chunk.count > limit {
                    self.push(Data(packet))
                    packet = [0x80 | UInt8((ms >> 7) & 0x3F)]
                }
                packet += chunk
            }
            if packet.count > 1 { self.push(Data(packet)) }
        }
    }

    private func push(_ data: Data) {
        guard let c = characteristic, let m = manager else { return }
        if !pending.isEmpty || !m.updateValue(data, for: c, onSubscribedCentrals: nil) {
            pending.append(data)
        }
    }

    // MARK: CBPeripheralManagerDelegate

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if peripheral.state == .poweredOn, characteristic == nil {
            let c = CBMutableCharacteristic(
                type: Self.characteristicUUID,
                properties: [.read, .writeWithoutResponse, .notify],
                value: nil,
                // The BLE-MIDI spec requires an encrypted link; this is what makes iOS ask to pair and
                // what makes macOS enable notifications.
                permissions: [.readEncryptionRequired, .writeEncryptionRequired])
            let s = CBMutableService(type: Self.serviceUUID, primary: true)
            s.characteristics = [c]
            characteristic = c
            peripheral.add(s)
        }
        report()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        NSLog("BLE event: service added error=%@", String(describing: error))
        beginAdvertisingIfReady()
        report()
    }

    private func beginAdvertisingIfReady() {
        guard wantAdvertising, let m = manager, m.state == .poweredOn, characteristic != nil, !m.isAdvertising else { return }
        m.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [Self.serviceUUID],
            CBAdvertisementDataLocalNameKey: "Pocket Surface",
        ])
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) { report() }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        NSLog("BLE event: Mac SUBSCRIBED (mtu payload %d)", central.maximumUpdateValueLength)
        if !centrals.contains(where: { $0.identifier == central.identifier }) { centrals.append(central) }
        report()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        NSLog("BLE event: Mac unsubscribed")
        centrals.removeAll { $0.identifier == central.identifier }
        report()
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        guard let c = characteristic else { return }
        while let first = pending.first {
            if peripheral.updateValue(first, for: c, onSubscribedCentrals: nil) { pending.removeFirst() } else { break }
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        NSLog("BLE event: read request")
        // BLE-MIDI: a read returns a valid packet with no MIDI message (header + timestamp only).
        request.value = Data([0x80, 0x80])
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        NSLog("BLE event: write request x%d", requests.count)
        for r in requests where r.characteristic.properties.contains(.write) {
            peripheral.respond(to: r, withResult: .success)
        }
    }

    // MARK: Status

    private func report() {
        let text: String
        switch manager?.state {
        case nil: text = "Off"
        case .poweredOn?:
            if !centrals.isEmpty { text = "Connected" }
            else if manager?.isAdvertising == true { text = "Waiting for the Mac" }
            else { text = wantAdvertising ? "Starting…" : "Off" }
        case .unauthorized?: text = "Bluetooth not allowed (Settings → Pocket Surface)"
        case .poweredOff?: text = "Bluetooth is off"
        default: text = "Bluetooth unavailable"
        }
        NSLog("BLE status: %@ (centrals=%d, advertising=%d)", text, centrals.count, manager?.isAdvertising == true ? 1 : 0)
        onChange?(text, centrals.count)
    }
}
