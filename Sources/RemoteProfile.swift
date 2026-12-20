import Foundation

/// The service filter defines discovery. A profile only adds device-specific behavior.
enum RemoteProfile: CaseIterable {
    case generic, xiaomi, chromecast
    static let chromecastName = "Chromecast Remote"

    struct Keyboard: Equatable {
        let vendor: Int
        let product: Int
    }

    var keyboard: Keyboard? {
        switch self {
        case .generic, .chromecast: return nil
        // Xiaomi keyboard IDs verified against taliove/MiVibe (MIT, see MiVibe-LICENSE).
        // https://github.com/taliove/MiVibe/blob/adc31b3e5d4c2292868a6dfbba4b4c8ac40926df/Sources/MiVibeCore/Remote/KeyReader.swift
        case .xiaomi: return Keyboard(vendor: 0x2717, product: 0x32B8)
        }
    }

    // Some Xiaomi firmware reports zero in place of the codec or start reason.
    var allowsZeroFields: Bool { self == .xiaomi }

    init(name: String?) {
        let aliases = ["小米蓝牙语音遥控器", "小米语音遥控器", "小米蓝牙遥控器 2", "MI RC",
                       "Xiaomi Bluetooth Remote 2", "Xiaomi Bluetooth Remote 2 Pro",
                       "Xiaomi Bluetooth Remote Control 2"]
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if name == Self.chromecastName {
            self = .chromecast
            return
        }
        self = aliases.contains { name.caseInsensitiveCompare($0) == .orderedSame } ? .xiaomi : .generic
    }
}
