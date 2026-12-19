import CoreBluetooth
import Foundation

protocol ATVVDevice {
    var identifier: UUID { get }
}

extension CBPeripheral: ATVVDevice {}

struct ATVVDiscovery<Device: ATVVDevice> {
    private enum Mode { case automatic, choosing, failed }
    private(set) var candidates: [Device] = []
    private var preferred: UUID?
    private var mode = Mode.automatic
    private var retriedTimeout = false
    private var retryAt: TimeInterval?
    private var retryDelay: TimeInterval = 2

    init(saved: String? = nil) {
        preferred = saved.flatMap(UUID.init(uuidString:))
    }

    var saved: String? { preferred?.uuidString }

    mutating func observe(_ devices: [Device], connected: Bool) -> Device? {
        for device in devices {
            if let index = candidates.firstIndex(where: { $0.identifier == device.identifier }) {
                candidates[index] = device
            } else {
                candidates.append(device)
            }
        }
        guard mode == .automatic else { return nil }
        if let preferred { return devices.first { $0.identifier == preferred } }
        if connected && devices.count > 1 { mode = .choosing }
        return connected && devices.count == 1 ? devices.first : nil
    }

    mutating func confirmed(_ device: Device) {
        preferred = device.identifier
        retriedTimeout = false
        retryAt = nil
        retryDelay = 2
        mode = .automatic
        candidates.removeAll()
    }

    mutating func retryTimeout(_ device: Device) -> Bool {
        guard mode == .automatic, device.identifier == preferred, !retriedTimeout else { return false }
        retriedTimeout = true
        return true
    }

    func retryDue(at now: TimeInterval) -> Bool {
        guard let retryAt else { return false }
        return now >= retryAt
    }

    mutating func restartSearch() {
        retryAt = nil
        candidates.removeAll()
        // A new search may retry a failed handshake, but respect an explicit switch.
        if mode == .failed { mode = .automatic }
    }

    mutating func requireSelection() {
        retryAt = nil
        mode = .choosing
        candidates.removeAll()
    }

    // Only a transient failure of the last working remote is safe to retry.
    @discardableResult
    mutating func rejected(retry device: Device? = nil, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        candidates.removeAll()
        retryAt = nil
        guard mode != .choosing else { return false }
        mode = .failed
        guard let device, device.identifier == preferred else { return false }
        retryAt = now + retryDelay
        retryDelay = min(30, retryDelay * 2)
        return true
    }
}

enum ATVV {
    // ATVV service UUID, characteristic prefixes and capability request from taliove/MiVibe (MIT, see MiVibe-LICENSE).
    // https://github.com/taliove/MiVibe/blob/adc31b3e5d4c2292868a6dfbba4b4c8ac40926df/Sources/MiVibeCore/Remote/RemoteManager.swift
    static var service: CBUUID { CBUUID(string: "AB5E0001-5A21-4F05-BC7D-AF01F617B664") }
    static var transmit: CBUUID { CBUUID(string: "AB5E0002-5A21-4F05-BC7D-AF01F617B664") }
    static var audio: CBUUID { CBUUID(string: "AB5E0003-5A21-4F05-BC7D-AF01F617B664") }
    static var control: CBUUID { CBUUID(string: "AB5E0004-5A21-4F05-BC7D-AF01F617B664") }
    static let getCapabilities = Data([0x0A, 0x01, 0x00, 0x00, 0x03, 0x03])

    enum Failure: String, Error {
        case invalid = "遥控器的语音能力回复不完整或无效"
        case version = "暂不支持此协议版本, 需要 ATVV 1.0"
        case codec = "暂不支持此音频格式, 需要 16 kHz ADPCM"
        case interaction = "此遥控器未启用按住说话模式"
        case channels = "无法建立遥控器语音通道"
        case timeout = "遥控器连接超时, 请唤醒后重试"

        var english: String {
            switch self {
            case .invalid: return "The remote returned incomplete voice capabilities."
            case .version: return "RemoteTalk requires ATVV 1.0."
            case .codec: return "RemoteTalk requires 16 kHz ADPCM audio."
            case .interaction: return "Push-to-talk is unavailable on this remote."
            case .channels: return "Could not open the remote’s audio channel."
            case .timeout: return "Connection timed out. Wake the remote and retry."
            }
        }
    }

    struct Capabilities {
        let frameBytes: Int
        private let profile: RemoteProfile

        init(_ bytes: [UInt8], profile: RemoteProfile) throws {
            guard bytes.count >= 3, bytes[0] == 0x0B else { throw Failure.invalid }
            guard bytes[1] == 1, bytes[2] == 0 else { throw Failure.version }
            guard bytes.count >= 9 else { throw Failure.invalid }
            frameBytes = Int(bytes[5]) << 8 | Int(bytes[6])
            guard frameBytes > 0 else { throw Failure.invalid }
            let legacy = profile.allowsZeroFields && bytes[3] == 0 && frameBytes == 120
            guard bytes[3] & 0x02 != 0 || legacy else { throw Failure.codec }
            guard bytes[4] == 0x03 else { throw Failure.interaction }
            self.profile = profile
        }

        func startFailure(_ bytes: [UInt8]) -> Failure? {
            guard bytes.count >= 4, bytes[0] == 0x04 else { return .invalid }
            guard bytes[2] == 0x02 else { return .codec }
            guard bytes[1] == 0x03 || (profile.allowsZeroFields && bytes[1] == 0) else { return .interaction }
            return nil
        }

        func syncFailure(_ bytes: [UInt8]) -> Failure? {
            guard bytes.count >= 7, bytes[0] == 0x0A, bytes[6] <= 88 else { return .invalid }
            // A dual-rate remote may change codec during an active recording.
            guard bytes[1] == 0x02 || (profile.allowsZeroFields && bytes[1] == 0) else { return .codec }
            return nil
        }
    }
}
