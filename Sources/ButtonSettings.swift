import Foundation

enum ButtonAction: String, Codable, CaseIterable {
    case native, newline, space, backspace, up, down, left, right

    var edit: Terminal.Edit? {
        switch self {
        case .native: return nil
        case .newline: return .newline
        case .space: return .space
        case .backspace: return .backspace
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        }
    }

    func label(in language: InterfaceLanguage) -> String {
        switch self {
        case .native: return language.text("保留原功能", "Native")
        case .newline: return language.text("换行", "New line")
        case .space: return language.text("空格", "Space")
        case .backspace: return language.text("退格", "Backspace")
        case .up: return language.text("光标向上", "Up")
        case .down: return language.text("光标向下", "Down")
        case .left: return language.text("光标向左", "Left")
        case .right: return language.text("光标向右", "Right")
        }
    }
}

struct ButtonSettings: Equatable {
    static let file = URL.applicationSupportDirectory.appending(path: "RemoteTalk/buttons.json", directoryHint: .notDirectory)
    private var actions: [String: ButtonAction] = [:]

    var chromecastNeedsListener: Bool {
        RemoteButton.chromecast.keys.contains { self[$0] == .newline }
    }

    subscript(_ button: RemoteButton) -> ButtonAction {
        get { actions[button.rawValue] ?? .native }
        set { actions[button.rawValue] = newValue }
    }

    init(newline: String? = nil, cursor: Bool = true) {
        self[.home] = .native
        self[.tv] = .native
        self[.menu] = .space
        self[.back] = .backspace
        self[.volumeUp] = cursor ? .up : .native
        self[.volumeDown] = cursor ? .down : .native
        switch newline {
        case "off": break
        case "tv": self[.tv] = .newline
        case "menu": self[.menu] = .newline
        case "back": self[.back] = .newline
        default: self[.home] = .newline
        }
    }

    // Preserve direct HID mapping and native key repeat for the volume buttons.
    func directArrow(for button: RemoteButton) -> UInt64? {
        guard button == .volumeUp || button == .volumeDown else { return nil }
        switch self[button] {
        case .right: return 0x4F
        case .left: return 0x50
        case .down: return 0x51
        case .up: return 0x52
        default: return nil
        }
    }

    static func loadOrCreate(from url: URL = file, legacy: Self) throws -> Self {
        do {
            return try read(url)
        } catch CocoaError.fileReadNoSuchFile {
            try legacy.write(to: url, create: true)
            return legacy
        } catch {
            throw VoiceError("无法读取 buttons.json, 请检查六个按键和动作名称", "Cannot read buttons.json. Check all six buttons and their actions.")
        }
    }

    private static func read(_ url: URL) throws -> Self {
        let data = try Data(contentsOf: url)
        let actions = try JSONDecoder().decode([String: ButtonAction].self, from: data)
        guard Set(actions.keys) == Set(RemoteButton.allCases.map(\.rawValue)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var settings = Self()
        settings.actions = actions
        return settings
    }

    func save(to url: URL = file, replacing previous: Self) throws {
        guard (try? Self.read(url)) == previous else {
            throw VoiceError("buttons.json 已更改或无法读取, 请重新读取", "buttons.json changed or is unreadable. Reload it first.")
        }
        try write(to: url, create: false)
    }

    private func write(to url: URL, create: Bool) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            if create {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
            try encoder.encode(actions).write(to: url, options: create ? .withoutOverwriting : .atomic)
        } catch {
            throw VoiceError("无法写入 buttons.json, 请检查文件权限", "Cannot write buttons.json. Check file permissions.")
        }
    }
}
