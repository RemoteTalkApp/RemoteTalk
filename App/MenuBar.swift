import AppKit
import Combine

@MainActor
final class MenuBar {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var observation: AnyCancellable?

    func observe(_ session: Session) {
        let remote = session.$recording.combineLatest(session.$busy, session.$ready, session.$language)
        observation = remote.sink { [weak self] values in self?.render(values) }
    }

    private func render(_ values: (Bool, Bool, Bool, InterfaceLanguage)) {
        guard let button = item.button else { return }
        let (recording, busy, ready, language) = values
        let color: NSColor
        let status: String
        if recording {
            color = .systemRed
            status = language.text("正在录音", "Recording")
        } else if busy {
            color = .systemBlue
            status = language.text("正在处理", "Processing")
        } else if ready {
            color = .systemGreen
            status = language.text("遥控器已连接", "Remote connected")
        } else {
            color = .systemOrange
            status = language.text("等待遥控器连接", "Waiting for remote")
        }
        let logo = NSImage.remoteTalkLogo
        button.image = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in
            logo.draw(in: rect)
            let dot = NSBezierPath(ovalIn: NSRect(x: 14, y: 1, width: 7, height: 7))
            NSColor.black.withAlphaComponent(0.85).setStroke()
            dot.lineWidth = 2
            dot.stroke()
            color.setFill()
            dot.fill()
            return true
        }
        let label = "RemoteTalk · \(status)"
        button.toolTip = label
        button.setAccessibilityLabel(label)
    }
}
