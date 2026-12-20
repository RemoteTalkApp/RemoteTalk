import Foundation

/// A schematic of the keys RemoteTalk supports, independent of the device artwork.
enum RemoteKey: Hashable {
    case direction(RemoteDirection), center, voice, mapped(RemoteButton)

    enum Role { case voice, send, navigation, editing, native }

    func role(_ settings: ButtonSettings) -> Role {
        switch self {
        case .voice: return .voice
        case .center: return .send
        case .direction: return .navigation
        case .mapped(let button):
            switch settings[button] {
            case .native: return .native
            case .up, .down, .left, .right: return .navigation
            case .newline, .space, .backspace: return .editing
            }
        }
    }
}

extension RemoteProfile {
    func diagramTitle(_ language: InterfaceLanguage) -> String {
        switch self {
        case .xiaomi: return language.text("小米蓝牙遥控器", "Xiaomi Remote")
        case .chromecast: return "Chromecast · G9N9N"
        case .generic: return language.text("通用语音遥控器", "Voice remote")
        }
    }

    var centerKey: UInt64? {
        switch self {
        case .xiaomi: return 0x7_0000_0028
        case .chromecast: return 0xC_0000_0041
        case .generic: return nil
        }
    }

    // Each row follows the D-pad. A voice-only profile never borrows another device's keys.
    var keyRows: [[RemoteKey]] {
        switch self {
        case .xiaomi:
            return [[.voice, .mapped(.tv)], [.mapped(.back), .mapped(.volumeUp)],
                    [.mapped(.home), .mapped(.volumeDown)], [.mapped(.menu)]]
        case .chromecast:
            return [[.mapped(.back), .voice], [.mapped(.home), .mapped(.menu)]]
        case .generic:
            return [[.voice]]
        }
    }

    var editableButtons: [RemoteButton] {
        keyRows.flatMap { $0 }.compactMap {
            if case .mapped(let button) = $0 { return button }
            return nil
        }
    }

    // Only verified hardware codes may be highlighted or silenced during a test.
    var testInputs: [UInt64: RemoteKey] {
        var inputs: [UInt64: RemoteKey] = [:]
        if let centerKey { inputs[centerKey] = .center }
        for direction in RemoteDirection.allCases {
            if let source = direction.source(self) { inputs[source] = .direction(direction) }
        }
        switch self {
        case .xiaomi:
            inputs[VoiceKey.f5] = .voice
            for button in editableButtons {
                inputs[VoiceKey.silent | UInt64(button.usage)] = .mapped(button)
            }
        case .chromecast:
            for (button, usage) in RemoteButton.chromecast {
                inputs[0xC_0000_0000 | UInt64(usage)] = .mapped(button)
            }
        case .generic: break
        }
        return inputs
    }
}
