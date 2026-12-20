import AppKit

/// One recording owns one destination. Once focus leaves, returning cannot rearm it.
struct DraftTarget {
    let terminal: Terminal
    private let focus: DraftFocus

    init(_ terminal: Terminal) {
        self.terminal = terminal
        focus = DraftFocus(pid: terminal.pid, stillFocused: terminal.stillFocused)
    }

    var destination: Terminal? { focus.valid ? terminal : nil }
}

final class DraftFocus {
    private let stillFocused: () -> Bool
    private(set) var valid = true
    private var observer: AXObserver?
    private var timer: Timer?

    init(pid: pid_t?, stillFocused: @escaping () -> Bool) {
        self.stillFocused = stillFocused
        // Some terminal panes change without posting AX notifications.
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in self?.checkFocus() }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        if let pid { observeFocus(pid) }
    }

    private func observeFocus(_ pid: pid_t) {
        var result: AXObserver?
        let callback: AXObserverCallback = { _, _, _, context in
            guard let context else { return }
            Unmanaged<DraftFocus>.fromOpaque(context).takeUnretainedValue().invalidate()
        }
        guard AXObserverCreate(pid, callback, &result) == .success, let result else { return }
        let app = AXUIElementCreateApplication(pid)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for name in [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(result, app, name as CFString, context)
        }
        observer = result
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(result), .commonModes)
    }

    func checkFocus() {
        if valid && !stillFocused() { invalidate() }
    }

    func invalidate() {
        valid = false
        timer?.invalidate()
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            self.observer = nil
        }
    }

    deinit { invalidate() }
}
