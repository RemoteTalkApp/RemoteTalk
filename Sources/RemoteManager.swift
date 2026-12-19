// Bluetooth discovery and connection handling adapted from taliove/MiVibe.
// Copyright (c) 2026 taliove. MIT license, see MiVibe-LICENSE.
// https://github.com/taliove/MiVibe/blob/adc31b3e5d4c2292868a6dfbba4b4c8ac40926df/Sources/MiVibeCore/Remote/RemoteManager.swift
import CoreBluetooth
import Foundation

/// Paired remotes may only appear in retrieveConnectedPeripherals.
public final class RemoteManager: NSObject {
    public static var serviceUUID: CBUUID { ATVV.service }
    private static let reacquireInterval: TimeInterval = 2

    public enum State: Equatable {
        case bluetoothUnavailable
        case searching
        case connecting
        case negotiating
        case incompatible(String)
        case ready
        case recording
    }

    var onStateChange: ((State) -> Void)?
    var onCandidates: (([String]) -> Void)?
    var onRecordingStart: (() -> Void)?
    var onRecordingFinish: ((Data?, Int) -> Void)?
    static let quietPreference = "postReleaseQuietMs"
    static var quietMs: Int {
        RemoteCapture.validQuietMs(UserDefaults.standard.integer(forKey: quietPreference))
    }
    var onDiscardedAudio: ((Int) -> Void)? {
        get { recording.onDiscardedAudio }
        set { recording.onDiscardedAudio = newValue }
    }

    public private(set) var state: State = .bluetoothUnavailable {
        didSet { if state != oldValue { onStateChange?(state) } }
    }

    private var central: CBCentralManager!
    private static let preferenceKey = "lastReadyRemote"
    private var discovery = ATVVDiscovery<CBPeripheral>(
        saved: UserDefaults.standard.string(forKey: RemoteManager.preferenceKey)
    )
    private var peripheral: CBPeripheral?
    private(set) var profile = RemoteProfile.generic
    private(set) var capabilities: ATVV.Capabilities?
    private var tx: CBCharacteristic?
    private var audio: CBCharacteristic?
    private var control: CBCharacteristic?
    private var capsRequested = false
    private var reacquireTimer: Timer?
    private let recording = RemoteCapture()
    private var negotiationTimer: Timer?

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public func connect() {
        search(state: .searching)
    }

    func resumeSearch() {
        guard central.state == .poweredOn else { return }
        if peripheral?.state == .disconnected { reset() }
        guard peripheral == nil else { return }
        if state == .incompatible(ATVV.Failure.timeout.rawValue) {
            restartCentral()
            return
        }
        central.stopScan()
        discovery.restartSearch()
        onCandidates?([])
        connect()
    }

    // A new scan on the same central can keep returning a stalled peripheral.
    // Drop only this app's session, leaving the system Bluetooth pairing intact.
    private func restartCentral() {
        stopReacquire()
        central.stopScan()
        central.delegate = nil
        discovery.restartSearch()
        onCandidates?([])
        state = .searching
        central = CBCentralManager(delegate: self, queue: .main)
    }

    private func search(state: State) {
        guard peripheral == nil, central.state == .poweredOn else { return }
        self.state = state
        reacquireTick()
        guard peripheral == nil else { return }
        central.scanForPeripherals(withServices: [Self.serviceUUID])
        startReacquire()
    }

    private func observe(_ devices: [CBPeripheral], connected: Bool) {
        guard peripheral == nil, central.state == .poweredOn else { return }
        let count = discovery.candidates.count
        if let match = discovery.observe(devices, connected: connected) {
            attach(match)
        } else if count != discovery.candidates.count {
            onCandidates?(discovery.candidates.map { $0.name ?? "ATVV 遥控器" })
        }
    }

    func select(_ index: Int) {
        guard discovery.candidates.indices.contains(index) else { return }
        attach(discovery.candidates[index])
    }

    func chooseAnother() {
        guard state != .recording, state != .connecting, state != .negotiating,
              central.state == .poweredOn else { return }
        central.stopScan()
        let previous = peripheral
        reset()
        if let previous { central.cancelPeripheralConnection(previous) }
        discovery.requireSelection()
        onCandidates?([])
        connect()
    }

    private func startReacquire() {
        guard reacquireTimer == nil else { return }
        let timer = Timer(
            timeInterval: Self.reacquireInterval,
            target: self,
            selector: #selector(reacquireTick),
            userInfo: nil,
            repeats: true
        )
        RunLoop.main.add(timer, forMode: .common)
        reacquireTimer = timer
    }

    private func stopReacquire() {
        reacquireTimer?.invalidate()
        reacquireTimer = nil
    }

    @objc private func reacquireTick() {
        guard peripheral == nil, central.state == .poweredOn else {
            stopReacquire()
            return
        }
        if discovery.retryDue(at: ProcessInfo.processInfo.systemUptime) {
            // Restart the scan too. A sleeping remote may only advertise once.
            resumeSearch()
            return
        }
        observe(central.retrieveConnectedPeripherals(withServices: [Self.serviceUUID]), connected: true)
    }

    private func attach(_ device: CBPeripheral) {
        guard peripheral == nil, central.state == .poweredOn else { return }
        central.stopScan()
        stopReacquire()
        discovery.restartSearch()
        onCandidates?([])
        peripheral = device
        profile = RemoteProfile(name: device.name)
        device.delegate = self
        state = .connecting
        central.connect(device)
        negotiationTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            self?.reject(.timeout, transient: true)
        }
    }

    private func reset() {
        peripheral?.delegate = nil
        peripheral = nil
        profile = .generic
        capabilities = nil
        tx = nil
        audio = nil
        control = nil
        capsRequested = false
        negotiationTimer?.invalidate()
        recording.cancel()
    }

    private func reject(_ reason: ATVV.Failure, transient: Bool = false) {
        guard let previous = peripheral else { return }
        reset()
        if previous.state != .disconnected { central.cancelPeripheralConnection(previous) }
        if reason == .timeout && discovery.retryTimeout(previous) {
            restartCentral()
            return
        }
        let retrying = discovery.rejected(retry: transient ? previous : nil)
        search(state: retrying ? .searching : .incompatible(reason.rawValue))
    }
}

extension RemoteManager: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        if central.state == .poweredOn {
            connect()
        } else {
            stopReacquire()
            reset()
            discovery.restartSearch()
            onCandidates?([])
            state = .bluetoothUnavailable
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard central === self.central else { return }
        // scanForPeripherals already filters by the full ATVV service UUID.
        observe([peripheral], connected: false)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === self.peripheral else { return }
        state = .negotiating
        peripheral.discoverServices([Self.serviceUUID])
    }

    public func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        guard central === self.central, peripheral === self.peripheral else { return }
        reject(.channels, transient: true)
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        guard central === self.central, peripheral === self.peripheral else { return }
        if state == .connecting || state == .negotiating {
            reject(.channels, transient: true)
            return
        }
        reset()
        connect()
    }
}

extension RemoteManager: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == ATVV.service })
        else { reject(.channels, transient: error != nil); return }
        peripheral.discoverCharacteristics([ATVV.transmit, ATVV.audio, ATVV.control], for: service)
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard peripheral === self.peripheral, service.uuid == ATVV.service else { return }
        guard error == nil, let channels = service.characteristics,
              let tx = channels.first(where: { $0.uuid == ATVV.transmit }),
              !tx.properties.intersection([.write, .writeWithoutResponse]).isEmpty,
              let audio = channels.first(where: { $0.uuid == ATVV.audio }), audio.properties.contains(.notify),
              let control = channels.first(where: { $0.uuid == ATVV.control }), control.properties.contains(.notify)
        else { reject(.channels, transient: error != nil); return }
        self.tx = tx
        self.audio = audio
        self.control = control
        peripheral.setNotifyValue(true, for: audio)
        peripheral.setNotifyValue(true, for: control)
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral === self.peripheral, characteristic === audio || characteristic === control else { return }
        guard error == nil, characteristic.isNotifying else { reject(.channels, transient: error != nil); return }
        guard audio?.isNotifying == true, control?.isNotifying == true, !capsRequested, let tx else { return }
        capsRequested = true
        let type: CBCharacteristicWriteType = tx.properties.contains(.write) ? .withResponse : .withoutResponse
        peripheral.writeValue(ATVV.getCapabilities, for: tx, type: type)
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if peripheral === self.peripheral, characteristic === tx, error != nil { reject(.channels, transient: true) }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral === self.peripheral, error == nil, let data = characteristic.value, !data.isEmpty else { return }
        if characteristic === audio, capabilities != nil {
            recording.append(data)
        } else if characteristic === control {
            handleControl([UInt8](data))
        }
    }

    private func handleControl(_ bytes: [UInt8]) {
        switch bytes[0] {
        case 0x0B where state == .negotiating && capsRequested:
            guard let peripheral else { return }
            do {
                capabilities = try ATVV.Capabilities(bytes, profile: profile)
            } catch {
                reject(error as? ATVV.Failure ?? .invalid)
                return
            }
            negotiationTimer?.invalidate()
            // Remember a remote only once its voice channel has passed negotiation.
            discovery.confirmed(peripheral)
            UserDefaults.standard.set(discovery.saved, forKey: Self.preferenceKey)
            state = .ready
        case 0x04:
            guard let capabilities else { return }
            if let failure = capabilities.startFailure(bytes) { reject(failure); return }
            guard recording.start(bytes) else { return }
            state = .recording
            onRecordingStart?()
        case 0x0A where state == .recording:
            if let failure = capabilities?.syncFailure(bytes) { reject(failure); return }
            recording.sync(bytes)
        case 0x00 where state == .recording:
            recording.end(quietMs: Self.quietMs) { [weak self] pcm, lateMs in
                guard let self else { return }
                self.state = .ready
                self.onRecordingFinish?(pcm, lateMs)
            }
        default:
            break
        }
    }
}
