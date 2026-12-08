import CoreBluetooth
import CupcakeTranscription
import Foundation
import Observation

struct BenchBLEDiscoveredDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
    let profileHint: String?
}

enum BenchBLEConnectionState: Equatable {
    case disconnected
    case connecting(deviceName: String)
    case connected(deviceName: String)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var connectedDeviceName: String? {
        if case .connected(let name) = self { return name }
        return nil
    }
}

@MainActor
@Observable
final class BenchBLEController {
    var bluetoothState: CBManagerState = .unknown
    var isScanning = false
    var showAllDevices = false
    var discoveredDevices: [BenchBLEDiscoveredDevice] = []
    var connectionState: BenchBLEConnectionState = .disconnected
    var latestReadings: [BenchBLEReading] = []
    var isRecording = false
    var recordedLog: [BenchBLEReading] = []
    var supportsPollCommand = false
    var lastError: String?

    private var centralManager: CBCentralManager?
    private var delegateProxy: CentralDelegateProxy?
    private var peripheralsByID: [UUID: CBPeripheral] = [:]
    private var connectedPeripheral: CBPeripheral?
    private var writeCharacteristic: CBCharacteristic?
    private var lineAccumulator = BenchBLELineAccumulator()
    private var pendingScanAfterPowerOn = false

    var stateSummary: String {
        switch connectionState {
        case .connected(let name):
            return "Connected to \(name)"
        case .connecting(let name):
            return "Connecting to \(name)…"
        case .disconnected:
            switch bluetoothState {
            case .poweredOn:
                return isScanning ? "Scanning for BLE lab instruments…" : "Bluetooth ready"
            case .poweredOff:
                return "Bluetooth is turned off"
            case .unauthorized:
                return "Bluetooth permission denied in System Settings"
            case .unsupported:
                return "Bluetooth Low Energy is not supported on this device"
            case .resetting:
                return "Bluetooth is resetting…"
            default:
                return "Initializing Bluetooth…"
            }
        }
    }

    func prepareIfNeeded() {
        guard centralManager == nil else { return }
        let proxy = CentralDelegateProxy(owner: self)
        delegateProxy = proxy
        centralManager = CBCentralManager(delegate: proxy, queue: nil)
    }

    func startScan() {
        lastError = nil
        prepareIfNeeded()
        guard let centralManager else { return }
        if centralManager.state != .poweredOn {
            pendingScanAfterPowerOn = true
            return
        }
        discoveredDevices = []
        isScanning = true
        let serviceFilter: [CBUUID]? = showAllDevices
            ? nil
            : BenchBLEGATTUUIDs.knownServiceUUIDs.map { CBUUID(string: $0) }
        centralManager.scanForPeripherals(
            withServices: serviceFilter,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func stopScan() {
        pendingScanAfterPowerOn = false
        centralManager?.stopScan()
        isScanning = false
    }

    func toggleShowAllDevices(_ newValue: Bool) {
        showAllDevices = newValue
        if isScanning {
            stopScan()
            startScan()
        }
    }

    func connect(deviceID: UUID) {
        lastError = nil
        guard let peripheral = peripheralsByID[deviceID], let centralManager else { return }
        stopScan()
        let name = discoveredDevices.first(where: { $0.id == deviceID })?.name ?? peripheral.name ?? "BLE Instrument"
        connectionState = .connecting(deviceName: name)
        connectedPeripheral = peripheral
        writeCharacteristic = nil
        supportsPollCommand = false
        lineAccumulator.reset()
        latestReadings = []
        centralManager.connect(peripheral, options: nil)
    }

    func disconnect() {
        stopScan()
        isRecording = false
        if let peripheral = connectedPeripheral, let centralManager {
            centralManager.cancelPeripheralConnection(peripheral)
        }
        connectedPeripheral = nil
        writeCharacteristic = nil
        supportsPollCommand = false
        connectionState = .disconnected
        lineAccumulator.reset()
    }

    func sendPollCommand(_ command: String = "S\r\n") {
        guard let peripheral = connectedPeripheral,
              let writeCharacteristic,
              let payload = command.data(using: .ascii) else {
            return
        }
        let writeType: CBCharacteristicWriteType = writeCharacteristic.properties.contains(.writeWithoutResponse)
            ? .withoutResponse
            : .withResponse
        peripheral.writeValue(payload, for: writeCharacteristic, type: writeType)
    }

    func startRecording() {
        recordedLog = []
        if !latestReadings.isEmpty {
            recordedLog.append(contentsOf: latestReadings)
        }
        isRecording = true
    }

    func stopRecording() -> [BenchBLEReading] {
        isRecording = false
        return recordedLog
    }

    func injectSimulatedPacket(characteristicUUID: String, data: Data, deviceName: String) {
        if !connectionState.isConnected {
            connectionState = .connected(deviceName: deviceName)
        }
        ingestIncomingData(uuid: characteristicUUID, data: data, deviceName: deviceName)
    }

    fileprivate func handleStateChange(_ state: CBManagerState) {
        bluetoothState = state
        if state == .poweredOn, pendingScanAfterPowerOn {
            pendingScanAfterPowerOn = false
            startScan()
        } else if state != .poweredOn {
            isScanning = false
        }
    }

    fileprivate func handleDiscovery(peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        let localName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map(\.uuidString) ?? []
        let profileHint = BenchBLEGATTUUIDs.profileDisplayName(forServiceUUIDs: serviceUUIDs)

        if !showAllDevices, localName == nil, profileHint == nil {
            return
        }
        let displayName = localName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? localName!
            : (profileHint ?? "Unnamed BLE Device")

        peripheralsByID[peripheral.identifier] = peripheral
        let entry = BenchBLEDiscoveredDevice(
            id: peripheral.identifier,
            name: displayName,
            rssi: rssi.intValue,
            profileHint: profileHint
        )
        if let idx = discoveredDevices.firstIndex(where: { $0.id == peripheral.identifier }) {
            discoveredDevices[idx] = entry
        } else {
            discoveredDevices.append(entry)
        }
        discoveredDevices.sort { $0.rssi > $1.rssi }
    }

    fileprivate func handleConnected(_ peripheral: CBPeripheral) {
        let name = discoveredDevices.first(where: { $0.id == peripheral.identifier })?.name ?? peripheral.name ?? "BLE Instrument"
        connectionState = .connected(deviceName: name)
        peripheral.delegate = delegateProxy
        peripheral.discoverServices(nil)
    }

    fileprivate func handleDisconnected(_ peripheral: CBPeripheral, error: Error?) {
        if connectedPeripheral?.identifier == peripheral.identifier {
            connectedPeripheral = nil
            writeCharacteristic = nil
            supportsPollCommand = false
            connectionState = .disconnected
            isRecording = false
            if let error {
                lastError = error.localizedDescription
            }
        }
    }

    fileprivate func handleServicesDiscovered(_ peripheral: CBPeripheral) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    fileprivate func handleCharacteristicsDiscovered(_ peripheral: CBPeripheral, for service: CBService) {
        for characteristic in service.characteristics ?? [] {
            let uuid = BenchBLEGATTUUIDs.normalizeUUID(characteristic.uuid.uuidString)
            if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: characteristic)
            }
            if characteristic.properties.contains(.read),
               [
                   BenchBLEGATTUUIDs.temperatureMeasurementChar,
                   BenchBLEGATTUUIDs.essTemperatureChar,
                   BenchBLEGATTUUIDs.essHumidityChar,
                   BenchBLEGATTUUIDs.essPressureChar,
                   BenchBLEGATTUUIDs.weightMeasurementChar,
               ].contains(uuid) {
                peripheral.readValue(for: characteristic)
            }
            if BenchBLEGATTUUIDs.serialWriteCharacteristics.contains(uuid),
               characteristic.properties.contains(.write) || characteristic.properties.contains(.writeWithoutResponse) {
                writeCharacteristic = characteristic
                supportsPollCommand = true
            }
        }
    }

    fileprivate func handleCharacteristicValue(_ characteristic: CBCharacteristic, peripheral: CBPeripheral) {
        guard let data = characteristic.value, !data.isEmpty else { return }
        let uuid = BenchBLEGATTUUIDs.normalizeUUID(characteristic.uuid.uuidString)
        let deviceName = connectionState.connectedDeviceName ?? peripheral.name ?? "BLE Instrument"
        ingestIncomingData(uuid: uuid, data: data, deviceName: deviceName)
    }

    private func ingestIncomingData(uuid: String, data: Data, deviceName: String) {
        let normalized = BenchBLEGATTUUIDs.normalizeUUID(uuid)
        let parsed: [BenchBLEReading]
        if BenchBLEGATTUUIDs.serialNotifyCharacteristics.contains(normalized) {
            let lines = lineAccumulator.append(data)
            parsed = lines.flatMap { BenchBLEGATTParser.parseSerialLine($0, deviceName: deviceName) }
        } else {
            parsed = BenchBLEGATTParser.parseCharacteristic(uuid: normalized, data: data, deviceName: deviceName)
        }
        guard !parsed.isEmpty else { return }
        latestReadings = parsed
        if isRecording {
            recordedLog.append(contentsOf: parsed)
        }
    }
}

private final class CentralDelegateProxy: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private weak var owner: BenchBLEController?

    init(owner: BenchBLEController) {
        self.owner = owner
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor [weak owner] in
            owner?.handleStateChange(state)
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]
        Task { @MainActor [weak owner] in
            var filtered: [String: Any] = [:]
            if let localName { filtered[CBAdvertisementDataLocalNameKey] = localName }
            if let serviceUUIDs { filtered[CBAdvertisementDataServiceUUIDsKey] = serviceUUIDs }
            owner?.handleDiscovery(peripheral: peripheral, advertisementData: filtered, rssi: RSSI)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor [weak owner] in
            owner?.handleConnected(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor [weak owner] in
            owner?.handleDisconnected(peripheral, error: error)
        }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor [weak owner] in
            owner?.handleDisconnected(peripheral, error: error)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor [weak owner] in
            owner?.handleServicesDiscovered(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor [weak owner] in
            owner?.handleCharacteristicsDiscovered(peripheral, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor [weak owner] in
            owner?.handleCharacteristicValue(characteristic, peripheral: peripheral)
        }
    }
}
