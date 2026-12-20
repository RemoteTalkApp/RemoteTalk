import AppKit

/// Direction-pad input only. Volume keys mapped to arrows remain independent.
enum RemoteDirection: CaseIterable {
    case left, right, up, down

    var edit: Terminal.Edit {
        switch self {
        case .left: return .left
        case .right: return .right
        case .up: return .up
        case .down: return .down
        }
    }

    // iTerm2 exposes stable AX identifiers even when its menu titles are localized.
    var menuID: String {
        switch self {
        case .left: return "Select Previous Tab"
        case .right: return "Select Next Tab"
        case .up: return "Previous Pane"
        case .down: return "Next Pane"
        }
    }

    func source(_ profile: RemoteProfile) -> UInt64? {
        switch profile {
        case .xiaomi:
            switch self {
            case .left: return 0x7_0000_0050
            case .right: return 0x7_0000_004F
            case .up: return 0x7_0000_0052
            case .down: return 0x7_0000_0051
            }
        case .chromecast:
            switch self {
            case .left: return 0xC_0000_0044
            case .right: return 0xC_0000_0045
            case .up: return 0xC_0000_0042
            case .down: return 0xC_0000_0043
            }
        case .generic: return nil
        }
    }
}

protocol SessionTarget {
    func stillFocused() -> Bool
    func send(_ edit: Terminal.Edit)
    func navigate(_ direction: RemoteDirection) -> Bool
}

final class SessionNavigation {
    static let delays = [0, 400, 600, 800, 1000, 1500, 2000]
    static let defaultDelay = 600
    static let preference = "iTermHoldMilliseconds"

    static func isITerm(_ bundleID: String?) -> Bool {
        bundleID == "com.googlecode.iterm2" || bundleID == "com.googlecode.iterm2-nightly"
    }

    static func savedDelay(_ preference: Int?) -> Int {
        preference.flatMap { delays.contains($0) ? $0 : nil } ?? defaultDelay
    }

    static func delay(bundleID: String?, preference: Int?) -> Int {
        isITerm(bundleID) ? savedDelay(preference) : 0
    }

    /// Never silence only part of a D-pad or take over another app's mapping.
    static func sources(profile: RemoteProfile, current: VoiceKey.Mapping, owned: VoiceKey.Mapping) -> [UInt64: RemoteDirection] {
        var result: [UInt64: RemoteDirection] = [:]
        for direction in RemoteDirection.allCases {
            guard let key = direction.source(profile), current[key] == nil || current[key] == owned[key] else { return [:] }
            result[key] = direction
        }
        return result
    }

    var onSwitch: (() -> Void)?
    private var sources: [UInt64: RemoteDirection] = [:]
    var isActive: Bool { !sources.isEmpty }
    private var delay = 0
    private var holds: [UInt64: DirectionHold] = [:]
    private let focused: () -> SessionTarget?

    init(focused: @escaping () -> SessionTarget? = {
        guard SessionNavigation.isITerm(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) else { return nil }
        return Terminal.focused()
    }) {
        self.focused = focused
    }

    func configure(_ keys: [UInt64: RemoteDirection] = [:], delay: Int = 0) {
        guard keys != sources || self.delay != delay else { return }
        for hold in holds.values { hold.cancel() }
        holds.removeAll()
        sources = keys
        self.delay = delay
    }

    @discardableResult
    func input(_ source: UInt64, down: Bool) -> Bool {
        guard let direction = sources[source] else { return false }
        if !down {
            holds.removeValue(forKey: source)?.release()
            return true
        }
        guard holds[source] == nil, let target = focused() else { return true }
        holds[source] = DirectionHold(milliseconds: delay) { [weak self] long in
            guard let self, target.stillFocused() else { return }
            if long {
                // An AX timeout does not prove that the tab or pane stayed put.
                self.onSwitch?()
                _ = target.navigate(direction)
            } else {
                target.send(direction.edit)
            }
        }
        return true
    }
}

/// Defer the arrow until key-up so a hold never edits the prompt before switching.
private final class DirectionHold {
    private var action: ((Bool) -> Void)?
    private var timer: Timer?
    private let deadline: TimeInterval

    init(milliseconds: Int, action: @escaping (Bool) -> Void) {
        self.action = action
        let interval = Double(milliseconds) / 1000
        deadline = ProcessInfo.processInfo.systemUptime + interval
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.finish(long: true) }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func release() { finish(long: ProcessInfo.processInfo.systemUptime >= deadline) }

    func cancel() {
        timer?.invalidate()
        action = nil
    }

    private func finish(long: Bool) {
        let run = action
        cancel()
        run?(long)
    }
}

extension Terminal: SessionTarget {
    // Look up menu actions by identifier only. Never read tab labels or terminal text.
    static func navigationItem(_ direction: RemoteDirection, pid: pid_t) -> AXUIElement? {
        func attribute(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(item, name as CFString, &value)
            return value
        }
        func children(_ item: AXUIElement) -> [AXUIElement] {
            attribute(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        func find(_ menu: AXUIElement, depth: Int) -> AXUIElement? {
            for item in children(menu) {
                if attribute(item, kAXIdentifierAttribute) as? String == direction.menuID { return item }
                if depth > 0, let submenu = children(item).first, let match = find(submenu, depth: depth - 1) {
                    return match
                }
            }
            return nil
        }
        guard let bar = attribute(AXUIElementCreateApplication(pid), kAXMenuBarAttribute),
              CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        for item in children(bar as! AXUIElement).reversed() {
            guard let menu = children(item).first,
                  children(menu).contains(where: { attribute($0, kAXIdentifierAttribute) as? String == "Edit Window Title" }) else { continue }
            return find(menu, depth: 2)
        }
        return nil
    }

    func navigate(_ direction: RemoteDirection) -> Bool {
        guard let item = Self.navigationItem(direction, pid: pid), stillFocused() else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }
}
