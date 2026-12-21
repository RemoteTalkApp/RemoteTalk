import SwiftUI
import WebKit
import CoreImage.CIFilterBuiltins
import Darwin

@MainActor
final class PhoneRemote: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    private struct DraftEdit: Decodable {
        let id: UUID
        let text: String
        let cursor: Int
    }

    enum State: Equatable { case off, opening, scan, approve(String), connected, failed }
    @Published private(set) var state = State.off
    private(set) var failureStage: String?
    private(set) var code: NSImage?
    private var page: WKWebView?
    private var timeout: Task<Void, Never>?
    private var watchdog: Task<Void, Never>?
    private var submission: Task<Void, Never>?
    private var input = PhoneInput()
    private var destination: DraftTarget?
    var recording: Bool { input.recording }
    var begin: (() -> Bool)?
    var end: ((Data, UUID) -> Void)?
    var abort: (() -> Void)?
    var updateDraft: ((String) -> Void)?
    var sent: ((Bool) -> Void)?
    private let origin: URL

    // Keep the unfinished preview out of normal launches. Loopback is for same-Mac tests.
    static let preview = ProcessInfo.processInfo.environment["REMOTETALK_PHONE_PREVIEW"]
    static var available: Bool { preview == "1" || preview == "local" }

    init(origin: URL? = nil) {
        self.origin = origin ?? URL(string: Self.preview == "local" ? "http://127.0.0.1:8787" :
                                     "https://phone.remotetalkapp.com")!
        super.init()
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(suspend), name: event, object: nil)
        }
    }

    @objc private func suspend() { disconnect() }

    // Supply Wi-Fi/Ethernet alternatives for WebKit's mDNS names. Never enumerate
    // tunnel addresses into the offer. The QR itself contains only the secret.
    private static func lanAddresses() -> [String] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(first) }
        var addresses = Set<String>()
        var cursor = head
        let active = UInt32(IFF_UP | IFF_RUNNING)
        while let entry = cursor?.pointee {
            cursor = entry.ifa_next
            guard entry.ifa_flags & active == active, let address = entry.ifa_addr,
                  Int32(address.pointee.sa_family) == AF_INET,
                  String(cString: entry.ifa_name).hasPrefix("en") else { continue }
            let ip = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr.s_addr.bigEndian
            let a = ip >> 24, b = ip >> 16 & 255
            guard a == 10 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b)) else { continue }
            addresses.insert("\(a).\(b).\(ip >> 8 & 255).\(ip & 255)")
        }
        return Array(addresses.sorted().prefix(4))
    }

    func pair() {
        disconnect()
        failureStage = nil
        guard let script = Bundle.main.url(forResource: "PhonePeer", withExtension: "js"),
              let peer = try? String(contentsOf: script, encoding: .utf8) else { state = .failed; return }
        let token = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        let qr = CIFilter.qrCodeGenerator()
        qr.message = Data((origin.absoluteString + "/#" + token).utf8)
        qr.correctionLevel = "M"
        guard let pixels = qr.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
              let image = CIContext().createCGImage(pixels, from: pixels.extent) else { state = .failed; return }
        code = NSImage(cgImage: image, size: .zero)
        state = .opening
        // Run only bundled code. The hosted mobile UI never gets a native script handler.
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.inactiveSchedulingPolicy = .none
        let socket = origin.absoluteString.replacingOccurrences(of: "^http", with: "ws", options: .regularExpression)
        let host = """
        const post = s => window.webkit.messageHandlers.remote.postMessage(s)
        let channel, latest, approved = false
        window.reply = value => {
            if (value.kind === "connected") approved = true
            latest = JSON.stringify({...value, reconnect: approved})
            if (channel?.readyState === "open") channel.send(latest)
        }
        PhonePeer.connect("\(socket)", "\(token)", true, {
            lanAddresses: \(Self.lanAddresses()),
            ready() {post("ready")},
            canResume() {return approved},
            open(dc) {
                channel = dc
                if (approved) dc.send(latest)
            },
            close(stage) {post("closed:" + stage)},
            message(data) {
                if (typeof data === "string" && data.startsWith("edit:") && data.length <= 16512) post(data)
                else if (typeof data === "string" && data.length <= 32) post(data === "ready" || data.startsWith("closed:") ? "invalid" : data)
                else if (data instanceof ArrayBuffer && data.byteLength <= 8192)
                    post("pcm:" + btoa(String.fromCharCode(...new Uint8Array(data))))
                else post("closed")
            }
        }).then(link => window.drop = link.close).catch(() => post("closed"))
        """
        config.userContentController.addUserScript(WKUserScript(source: peer + "\n" + host,
                                                                injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        config.userContentController.add(self, name: "remote")
        let web = WKWebView(frame: .zero, configuration: config)
        page = web
        web.navigationDelegate = self
        web.loadHTMLString("<!doctype html><title>RemoteTalk</title>", baseURL: origin)
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(90))
            if !Task.isCancelled { self?.disconnect(failed: true) }
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === page { disconnect(failed: true) }
    }

    func approve() {
        guard case .approve = state else { return }
        timeout?.cancel()
        input.approve()
        state = .connected
        reply("connected")
    }

    func disconnect(failed: Bool = false) {
        timeout?.cancel()
        submission?.cancel()
        submission = nil
        watchdog?.cancel()
        if input.recording { abort?() }
        input.disconnect()
        destination = nil
        page?.configuration.userContentController.removeScriptMessageHandler(forName: "remote")
        page?.evaluateJavaScript("window.drop?.()")
        page = nil
        code = nil
        state = failed ? .failed : .off
    }

    func invalidateTarget() { destination = nil }

    func cancel(_ reason: String = "cancelled") {
        submission?.cancel()
        submission = nil
        watchdog?.cancel()
        if input.recording { abort?() }
        input.cancel()
        destination = nil
        reply(reason)
    }

    private func cancelCapture(_ reason: String) {
        watchdog?.cancel()
        if input.recording { abort?() }
        input.cancelCapture()
        if input.reviewing { updateDraft?(input.text) }
        reply(reason)
    }

    func failRecognition(_ id: UUID) {
        if input.pending == id { cancelCapture("failed") }
    }

    @discardableResult
    func finishRecognition(_ id: UUID, draft: String, target: DraftTarget?) -> Bool {
        let continuing = input.reviewID != nil
        guard input.review(draft, id: id) else { return false }
        // A later hold cannot silently redirect an earlier unsent instruction.
        if !continuing { destination = target }
        updateDraft?(input.text)
        reply("draft")
        return true
    }

    private func reply(_ kind: String) {
        guard input.approved else { return }
        let split = input.text.index(input.text.startIndex, offsetBy: input.cursor)
        var data = ["kind": kind, "left": String(input.text[..<split]), "right": String(input.text[split...])]
        data["draftID"] = input.reviewID?.uuidString
        if input.reviewing, destination?.destination == nil { data["target"] = "missing" }
        page?.callAsyncJavaScript("window.reply(data)", arguments: ["data": data], in: nil, in: .page)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let page, message.webView === page, message.frameInfo.isMainFrame,
              let key = message.body as? String else { return }
        if key == "closed" || key.hasPrefix("closed:") {
            if state != .connected, key.hasPrefix("closed:") { failureStage = String(key.dropFirst(7)) }
            disconnect(failed: true)
            return
        }
        if state == .opening, key == "ready" { state = .scan; return }
        if state == .scan, key.range(of: #"^pair:[0-9]{6}$"#, options: .regularExpression) != nil {
            state = .approve(String(key.suffix(6)))
            code = nil
            return
        }
        guard input.approved else { return }
        if key.hasPrefix("pcm:") {
            guard input.recording else { return }
            guard let chunk = Data(base64Encoded: String(key.dropFirst(4))), input.append(chunk) else {
                abort?()
                cancelCapture("failed")
                return
            }
        } else if key == "start" {
            guard !input.recording, input.pending == nil else { return }
            guard submission == nil else { reply("busy"); return }
            guard begin?() == true else { reply("busy"); return }
            _ = input.start()
            watchdog = Task { [weak self] in
                try? await Task.sleep(for: .seconds(65))
                if !Task.isCancelled { self?.cancelCapture("failed") }
            }
            reply("recording")
        } else if key == "cancel", input.recording {
            cancelCapture("cancelled")
        } else if key == "finish", input.recording {
            watchdog?.cancel()
            guard let capture = input.finish() else { abort?(); cancelCapture("short"); return }
            reply("processing")
            end?(capture.pcm, capture.id)
        } else if key.hasPrefix("hold:"), !input.recording, input.pending == nil {
            guard let direction = ["left": RemoteDirection.left, "right": .right, "up": .up, "down": .down][String(key.dropFirst(5))],
                  SessionNavigation.isITerm(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""),
                  let terminal = Terminal.focused() else { cancel("focus"); return }
            cancel(terminal.navigate(direction) ? "switched" : "focus")
        } else if key.hasPrefix("edit:"), input.reviewing {
            guard let edit = try? JSONDecoder().decode(DraftEdit.self, from: Data(key.dropFirst(5).utf8)),
                  input.replaceDraft(edit.text, cursorUTF16: edit.cursor, id: edit.id) else {
                reply("editRejected")
                return
            }
            // Keep the original DraftTarget, even if the Mac changed panes during editing.
            updateDraft?(input.text)
            reply("edited")
        } else if key == "target", input.reviewing, destination?.destination == nil {
            // Explicitly selecting a new target never submits the retained draft.
            guard let terminal = Terminal.focused() else { reply("noTerminal"); return }
            destination = DraftTarget(terminal)
            reply("draft")
        } else if key == "send", input.reviewing {
            // A failed preflight is safe to retry. Once typing starts, never replay partial input.
            guard let terminal = destination?.destination, terminal.stillFocused() else {
                destination = nil
                sent?(false)
                reply("draft")
                return
            }
            guard let draft = input.takeDraft() else { reply("draft"); return }
            submission = Task { [weak self] in
                guard let self, !Task.isCancelled else { return }
                let ok = await destination?.destination?.sendPhoneDraft(draft) {
                    self.destination?.destination != nil
                } ?? false
                guard !Task.isCancelled else { return }
                submission = nil
                destination = nil
                sent?(ok)
                reply(ok ? "sent" : "focus")
            }
        } else if input.reviewing {
            input.edit(key)
            updateDraft?(input.text)
            reply("draft")
        }
    }
}

struct PhoneButton: View {
    @ObservedObject var phone: PhoneRemote
    let language: InterfaceLanguage
    let suggestPhone: Bool
    @State private var visible = false

    var body: some View {
        if suggestPhone {
            Text(phone.state == .connected
                 ? language.text("请选中终端输入框, 在手机上按住说话", "Focus a terminal prompt, then hold to talk on your phone.")
                 : language.text("没有遥控器? 先用手机试试 (测试版)", "No remote? Try your phone (beta)."))
                .font(.callout).foregroundStyle(.secondary)
            Spacer()
        }
        Button {
            if phone.state != .connected { phone.pair() }
            visible = true
        } label: {
            Label(phone.state == .connected ? language.text("手机已连接", "Phone connected") :
                  language.text("连接手机", "Connect Phone"), systemImage: "iphone")
        }
        // A transient popover dismisses when a permission panel returns focus to the Mac.
        .sheet(isPresented: $visible) {
            VStack(spacing: 14) {
                Text(language.text("手机遥控器 (测试版)", "Phone Remote (Beta)")).font(.headline)
                switch phone.state {
                case .opening: ProgressView()
                case .scan:
                    if let code = phone.code {
                        Image(nsImage: code).interpolation(.none).resizable().frame(width: 208, height: 208)
                            .padding(16).background(.white)
                    }
                    Text(language.text("用同一网络中的手机扫码, 90 秒内有效. 请勿分享二维码.",
                                       "Scan on the same network within 90 seconds. Keep this code private."))
                    Text(language.text("确认前, 扫码设备就能看到 Mac 的局域网地址.",
                                       "The scanning device can see your Mac’s local IP addresses before approval."))
                        .font(.callout).foregroundStyle(.secondary)
                case .approve(let digits):
                    Text(digits).font(.system(size: 32, weight: .medium, design: .monospaced))
                    Text(language.text("核对手机上的数字后再允许. 手机可使用 Mac 当前的语音服务, 切换 iTerm2 会话和发送终端指令.",
                                       "Match this number on your phone. Approval allows dictation with your Mac’s selected service, iTerm2 switching and sending terminal commands."))
                    Button(language.text("数字一致, 允许", "Numbers match, allow")) { phone.approve(); visible = false }
                case .connected:
                    Text(language.text("保持手机网页在前台, 在 Mac 上选中目标终端.", "Keep the page visible and focus a terminal on your Mac."))
                case .off, .failed:
                    if let stage = phone.failureStage {
                        Text(language.text("配对失败", "Pairing failed") + " · " + stage).font(.callout.monospaced())
                    }
                    Text(language.text("请检查两端的本地网络权限和 Wi-Fi, 再重新配对.", "Check local network permissions and Wi-Fi on both devices, then pair again."))
                    Button(language.text("重新配对", "Pair again")) { phone.pair() }
                }
                Link(language.text("手机遥控隐私说明", "Phone remote privacy"),
                     destination: URL(string: language.text("https://remotetalkapp.com/privacy/?lang=zh#phone-remote",
                                                           "https://remotetalkapp.com/privacy/#phone-remote"))!)
                    .font(.callout)
                Button(phone.state == .connected ? language.text("断开", "Disconnect") : language.text("取消", "Cancel")) {
                    phone.disconnect()
                    visible = false
                }
            }
            .multilineTextAlignment(.center).frame(width: 274).padding(20)
            .onDisappear { if phone.state != .connected { phone.disconnect() } }
        }
    }
}
