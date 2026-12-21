import AppKit
import ApplicationServices

/// Keep only accessibility references. Never read the terminal's text.
struct Terminal {
    let pid: pid_t
    private let window: AXUIElement
    private let element: AXUIElement

    static var isFrontmost: Bool {
        let supported = ["com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
                         "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm",
                         "dev.warp.Warp-Stable", "com.googlecode.iterm2-nightly"]
        return supported.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
    }

    static func focused() -> Terminal? {
        guard isFrontmost, let app = NSWorkspace.shared.frontmostApplication,
              AXIsProcessTrusted() else { return nil }
        let target = AXUIElementCreateApplication(app.processIdentifier)
        func read(_ name: String) -> AXUIElement? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(target, name as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
        guard let window = read(kAXFocusedWindowAttribute),
              let element = read(kAXFocusedUIElementAttribute) else { return nil }
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &role)
        guard role as? String != kAXSecureTextFieldSubrole else { return nil }
        return Terminal(pid: app.processIdentifier, window: window, element: element)
    }

    enum Edit: CGKeyCode {
        case submit = 36
        case newline = 38 // Codex uses Ctrl-J. Plain Return submits.
        case space = 49
        case backspace = 51
        case left = 123, right = 124, down = 125, up = 126

        func event(down: Bool) -> CGEvent? {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: rawValue, keyDown: down)
            event?.flags = self == .newline ? .maskControl : []
            return event
        }
    }

    func send(_ edit: Edit) { _ = postEdit(edit) }

    private func postEdit(_ edit: Edit) -> Bool {
        guard let down = edit.event(down: true), let up = edit.event(down: false),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
        down.postToPid(pid)
        up.postToPid(pid)
        return true
    }

    func stillFocused() -> Bool {
        guard let live = Self.focused() else { return false }
        return pid == live.pid && CFEqual(window, live.window) && CFEqual(element, live.element)
    }

    // Only a confirmed phone draft may submit. Insert line breaks as Ctrl-J, never Return.
    @MainActor
    func sendPhoneDraft(_ draft: String, valid: () -> Bool) async -> Bool {
        await Self.deliverPhoneDraft(draft, stillFocused: { valid() && stillFocused() },
                                     typeLine: typeDraft, post: postEdit)
    }

    @MainActor
    static func deliverPhoneDraft(_ draft: String, stillFocused: () -> Bool,
                                  typeLine: (String) -> Bool, post: (Edit) -> Bool) async -> Bool {
        guard !Task.isCancelled, stillFocused() else { return false }
        let lines = draft.components(separatedBy: "\n")
        for (index, line) in lines.enumerated() {
            if index > 0 {
                guard stillFocused(), post(.newline) else { return false }
            }
            guard typeLine(line) else { return false }
        }
        // Codex treats Return immediately after a burst of characters as pasted text.
        // Keep the main actor available for disconnects and focus changes during the gap.
        do { try await Task.sleep(for: .milliseconds(250)) }
        catch { return false }
        return !Task.isCancelled && stillFocused() && post(.submit)
    }

    func typeDraft(_ text: String) -> Bool {
        Self.deliverDraft(text, stillFocused: stillFocused) { character in
            let units = Array(String(character).utf16)
            guard units.count <= 20, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return false }
            down.flags = []
            up.flags = []
            down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            down.postToPid(pid)
            up.postToPid(pid)
            return true
        }
    }

    static func deliverDraft(_ text: String, stillFocused: () -> Bool, emit: (Character) -> Bool) -> Bool {
        // Tabs and panes share a PID. Check the original AX destination for every character.
        for character in text {
            guard stillFocused(), emit(character) else { return false }
        }
        return true
    }
}
