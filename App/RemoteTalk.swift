import SwiftUI
import Speech
import IOKit.hidsystem

@MainActor
final class Session: ObservableObject {
    @Published var language = InterfaceLanguage.current {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: InterfaceLanguage.preference) }
    }
    @Published var connection = InterfaceMessage("等待蓝牙授权", "Waiting for Bluetooth access")
    @Published var candidates: [String] = []
    var hasEditProfile: Bool { ready && remote.profile.keyboard != nil }
    var isChromecast: Bool { ready && remote.profile == .chromecast }
    var canSendWithOK: Bool { hasEditProfile || (isChromecast && keys.shortcutsReady) }
    var frameBytes: Int? { remote.capabilities?.frameBytes }
    @Published var message = InterfaceMessage("按住语音键说话, 松开后查看文字", "Hold the voice button to speak. Release to see the draft.")
    let developerModel = LocalSpeechModel()
    @Published var lastDraft = ""
    @Published var recording = false
    @Published var busy = false
    @Published var ready = false
    @Published var trusted = AXIsProcessTrusted()
    @Published var keyReady = false
    @Published var received = 0
    @Published var lateMs = 0
    @Published var discardedMs = 0
    let replay = AudioReplay()
    let historyReplay = AudioReplay()
    @Published var history = DictationHistory()
    @Published var historyStatus: InterfaceMessage?
    private var replayID: UUID?
    var showHistory: (() -> Void)?
    @Published private(set) var buttons = ButtonSettings(
        newline: UserDefaults.standard.string(forKey: "newlineKey"),
        cursor: UserDefaults.standard.object(forKey: "cursorKeys") as? Bool ?? true)
    @Published private(set) var buttonError: InterfaceMessage?
    @Published var needsInputPermission = false
    @Published var shortcutError = false
    private var retry: Task<Void, Never>?
    private let keys = VoiceKey()
    let phone = PhoneRemote()
    private let remote = RemoteManager()
    private var target: DraftTarget?
    private var accepted = false
    var reveal: (() -> Void)?

    var buttonProfile: RemoteProfile? { ready ? remote.profile : nil }
    @Published private(set) var testingButtons = false
    @Published private(set) var testKey: RemoteKey?

    func startButtonTest() -> Bool {
        guard !busy, !recording, let profile = buttonProfile, AXIsProcessTrusted() else { return false }
        retry?.cancel()
        testingButtons = keys.startTest(profile: profile) { [weak self] key, down in
            guard let self, self.testingButtons else { return }
            if down { self.testKey = key }
            else if self.testKey == key && (key != .voice || !self.recording) { self.testKey = nil }
        }
        if !testingButtons { checkKeys() }
        return testingButtons
    }

    func stopButtonTest() {
        guard testingButtons else { return }
        testingButtons = false
        testKey = nil
        keys.restore()
        checkKeys()
    }

    var navigationDelay: Int {
        let saved = UserDefaults.standard.object(forKey: SessionNavigation.preference) as? Int
        return SessionNavigation.savedDelay(saved)
    }

    func saveNavigationDelay(_ delay: Int) {
        guard delay != navigationDelay else { return }
        UserDefaults.standard.set(delay, forKey: SessionNavigation.preference)
        checkKeys()
    }

    init() {
        developerModel.update(OnDevice.developerTerms)
        // A draft stays local even if the user navigates away and back during recognition.
        keys.navigation.onSwitch = { [weak self] in
            self?.phone.invalidateTarget()
            self?.target = nil
        }
        reloadButtons()
        remote.onStateChange = { [weak self] state in self?.update(state) }
        remote.onCandidates = { [weak self] names in self?.candidates = names }
        phone.begin = { [weak self] in
            guard let self, !busy, !recording, !testingButtons else { return false }
            begin()
            recording = accepted
            return accepted
        }
        phone.abort = { [weak self] in
            guard let self else { return }
            accepted = false
            recording = false
            target = nil
            message = InterfaceMessage("手机录音已取消", "Phone recording cancelled.")
        }
        phone.end = { [weak self] data, id in
            self?.recording = false
            self?.end(data, lateMs: 0, phoneID: id)
        }
        phone.updateDraft = { [weak self] text in self?.lastDraft = text }
        phone.sent = { [weak self] success in
            self?.message = success ? InterfaceMessage("已发送", "Sent.") :
                InterfaceMessage("目标已改变或输入中断, 请核对终端", "Focus changed or typing stopped. Check the terminal.")
        }
        remote.onRecordingStart = { [weak self] in
            guard let self, !phone.recording else { return }
            if !busy && phone.state == .connected { phone.cancel() }
            begin()
        }
        remote.onRecordingFinish = { [weak self] data, lateMs in
            guard let self, !phone.recording else { return }
            end(data, lateMs: lateMs)
        }
        remote.onDiscardedAudio = { [weak self] ms in
            self?.discardedMs = ms
        }
    }

    func reloadButtons() {
        do {
            buttons = try ButtonSettings.loadOrCreate(legacy: buttons)
            buttonError = nil
            checkKeys()
        } catch {
            buttonError = InterfaceMessage(error: error)
        }
    }

    func saveButtons(_ updated: ButtonSettings) throws {
        try updated.save(replacing: buttons)
        buttons = updated
        buttonError = nil
        checkKeys()
    }

    func update(_ state: RemoteManager.State) {
        let wasConnected = ready
        recording = phone.recording || state == .recording
        ready = state == .recording || state == .ready
        switch state {
        case .bluetoothUnavailable: connection = InterfaceMessage("请检查蓝牙开关和授权", "Check Bluetooth and its permissions")
        case .searching: connection = InterfaceMessage("正在寻找遥控器, 按方向键唤醒", "Press an arrow key to wake the remote")
        case .connecting: connection = InterfaceMessage("正在连接遥控器", "Connecting to the remote")
        case .negotiating: connection = InterfaceMessage("正在检测语音能力", "Checking voice support")
        case .incompatible(let reason): connection = InterfaceMessage(reason, ATVV.Failure(rawValue: reason)?.english ?? reason)
        case .ready: connection = InterfaceMessage("支持按住说话, 松开后识别", "Ready for push-to-talk")
        case .recording: connection = InterfaceMessage("正在收音", "Recording")
        }
        if ready && (!wasConnected || (state == .ready && (hasEditProfile || isChromecast) && (!keyReady || shortcutError))) {
            checkKeys()
        } else if !ready && wasConnected {
            stopButtonTest()
            retry?.cancel()
            keys.restore()
            needsInputPermission = false
            shortcutError = false
            keyReady = false
            if accepted && !phone.recording {
                accepted = false
                message = InterfaceMessage("蓝牙连接中断, 请重新说一遍", "Bluetooth disconnected. Please try again.")
                target = nil
            }
        }
    }

    func chooseAnother() { remote.chooseAnother() }
    func selectRemote(_ index: Int) { remote.select(index) }

    func checkConnection() {
        if ready { checkKeys() }
        else if !busy { remote.resumeSearch() }
    }

    func wake() {
        remote.resumeSearch()
        checkKeys()
    }

    func frontAppChanged(to pid: pid_t?) {
        phone.invalidateTarget()
        if let target, target.terminal.pid != pid { self.target = nil }
        checkKeys()
    }

    func checkKeys() {
        guard !testingButtons else { return }
        retry?.cancel()
        trusted = AXIsProcessTrusted()
        guard hasEditProfile || isChromecast else { return }
        applyKeys()
        // HID services can appear slightly after Bluetooth audio is ready.
        if !keyReady || shortcutError {
            retry = Task { [weak self] in
                for _ in 0..<6 {
                    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                    guard let self, self.hasEditProfile || self.isChromecast else { return }
                    self.applyKeys()
                    if self.keyReady && !self.shortcutError { return }
                }
            }
        }
    }

    private func applyKeys() {
        let inTerminal = Terminal.isFrontmost
        keys.navigationDelay = SessionNavigation.delay(
            bundleID: NSWorkspace.shared.frontmostApplication?.bundleIdentifier, preference: navigationDelay)
        keyReady = keys.prepare(profile: remote.profile, buttons: buttons,
                                inTerminal: inTerminal, trusted: trusted)
        if isChromecast {
            needsInputPermission = keys.needsChromecastListener(buttons) && VoiceKey.needsInputAccess(
                trusted: trusted, listening: keys.listening, access: IOHIDCheckAccess(kIOHIDRequestTypeListenEvent))
            shortcutError = trusted && inTerminal && !keyReady && !needsInputPermission
        } else {
            needsInputPermission = VoiceKey.needsInputAccess(trusted: trusted, listening: keys.listening,
                access: IOHIDCheckAccess(kIOHIDRequestTypeListenEvent))
            shortcutError = trusted && !needsInputPermission && (!keys.listening || (inTerminal && !keys.shortcutsReady))
        }
        if trusted && !needsInputPermission && keys.navigationDelay > 0 && !keys.navigation.isActive {
            shortcutError = true
        }
    }

    func finish() {
        phone.disconnect()
        developerModel.update([])
        replay.clear()
        historyReplay.clear()
        history.clear()
        retry?.cancel()
        keys.restore()
    }

    private func begin() {
        if testingButtons {
            accepted = false
            testKey = .voice
            return
        }
        replay.clear()
        replayID = nil
        historyReplay.clear()
        received = 0
        lateMs = 0
        discardedMs = 0
        guard !busy else {
            accepted = false
            message = InterfaceMessage("上一段还在识别, 请稍后再说", "Still transcribing the last recording. Please wait.")
            return
        }
        accepted = true
        target = Terminal.focused().map(DraftTarget.init)
        message = InterfaceMessage("松开语音键后开始识别", "Release the voice button to transcribe.")
    }

    func clearRecording() {
        if let replayID { history.clearAudio(for: replayID) }
        self.replayID = nil
        replay.clear()
        historyReplay.clear()
    }

    func removeHistory(_ id: UUID? = nil) {
        historyReplay.clear()
        historyStatus = nil
        if let replayID, (id == nil || replayID == id), history.entries.contains(where: { $0.id == replayID }) {
            replay.clear()
            self.replayID = nil
        }
        if let id { history.remove(id) } else { history.clear() }
    }

    private func recognize(_ pcm: Data) async throws -> String {
        let model = developerModel.modelForRequest()
        defer { withExtendedLifetime(model) {} }
        return try await OnDevice().recognize(pcm, model: model?.configuration)
    }

    // A retry only creates a comparison. It never types into the terminal.
    func retryHistory(_ id: UUID) {
        guard !busy, !recording, let pcm = history.entries.first(where: { $0.id == id })?.audio else { return }
        busy = true
        historyStatus = InterfaceMessage("正在重新识别...", "Transcribing again...")
        Task {
            defer { busy = false }
            do {
                let output = try await recognize(pcm)
                guard let text = Draft.clean(output) else {
                    throw VoiceError("没有识别出文字", "No speech recognized.")
                }
                history.setRetry(text, for: id)
                historyStatus = InterfaceMessage("已更新对比结果, 原草稿保留", "New result ready. Original draft kept.")
            } catch {
                historyStatus = InterfaceMessage(error: error)
            }
        }
    }

    private func end(_ pcm: Data?, lateMs: Int, phoneID: UUID? = nil) {
        if testingButtons && testKey == .voice { testKey = nil }
        guard accepted else { return }
        accepted = false
        guard let pcm else {
            target = nil
            message = InterfaceMessage("录音超过 60 秒, 请分段说话", "Recording exceeded 60 seconds. Try shorter segments.")
            return
        }
        replay.replace(with: pcm)
        received = pcm.count / 32
        self.lateMs = lateMs
        guard received >= 100 else {
            target = nil
            message = InterfaceMessage("录音过短, 请按住语音键再说", "Recording too short. Hold the button while speaking.")
            return
        }
        let id = UUID()
        replayID = id
        busy = true
        message = InterfaceMessage("正在转成文字", "Transcribing")
        Task {
            defer {
                if let phoneID { phone.failRecognition(phoneID) }
                target = nil
                busy = false
            }
            do {
                let output = try await recognize(pcm)
                guard let draft = Draft.local(output) else { throw VoiceError("没有识别出文字, 请再试一次", "No text recognized. Try again.") }
                lastDraft = draft
                history.add(id: id, transcript: output, draft: draft, audio: pcm)
                if let phoneID {
                    if phone.finishRecognition(phoneID, draft: draft, target: target) {
                        message = InterfaceMessage("草稿已保留, 请在手机上核对", "Draft saved. Review on your phone.")
                    } else {
                        message = InterfaceMessage("草稿已保留在 Mac 上", "Draft saved on your Mac.")
                    }
                    return
                }
                if target?.destination?.typeDraft(draft) == true {
                    message = canSendWithOK
                        ? InterfaceMessage("请在终端检查文字, 按 OK 发送", "Review in the terminal, then press OK to send.")
                        : InterfaceMessage("请在终端检查文字, 按回车发送", "Review in the terminal, then press Return to send.")
                } else {
                    message = InterfaceMessage("草稿已保留, 可复制到目标窗口", "Draft ready. Copy it to your target window.")
                    reveal?()
                }
            } catch {
                history.add(id: id, transcript: nil, draft: nil, audio: pcm)
                message = InterfaceMessage(error: error)
                reveal?()
            }
        }
    }
}

private struct ReplayControls: View {
    let session: Session
    let language: InterfaceLanguage
    @ObservedObject var replay: AudioReplay
    let discardedMs: Int

    var body: some View {
        HStack {
            Button { session.historyReplay.clear(); replay.toggle() } label: {
                Label(replay.playing ? language.text("停止回放", "Stop Replay") : language.text("回放上一段", "Replay"),
                      systemImage: replay.playing ? "stop.fill" : "play.fill")
            }
            .disabled(!replay.available)
            .help(language.text("在本机回放最新录音. 历史记录可单独设置保留条数.", "Play the latest clip locally. History has a separate retention setting."))
            if replay.failed {
                Text(language.text("回放失败, 请检查声音输出", "Check your audio output.")).font(.caption).foregroundStyle(.orange)
            } else if replay.available || discardedMs > 0 {
                Text(language.text("迟到未录 \(discardedMs) 毫秒", "\(discardedMs) ms missed")).font(.caption).monospacedDigit()
                    .foregroundStyle(discardedMs > 0 ? Color.orange : Color.secondary)
                    .help(language.text("录音结束后才收到的音频时长, 未计入回放和识别", "Audio received after recording ended is excluded from playback and transcription."))
            }
            Spacer()
            Button(language.text("历史", "History")) { session.showHistory?() }
            Button(language.text("清除录音", "Clear Recording")) { session.clearRecording() }
                .disabled(!replay.available || session.busy)
        }
    }
}

extension NSImage {
    // Load the artwork directly to avoid the system icon frame at menu-bar size.
    static let remoteTalkLogo: NSImage = Bundle.main.url(forResource: "RemoteTalk", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage
}

struct ControlPanel: View {
    @ObservedObject var session: Session
    private var language: InterfaceLanguage { session.language }
    @AppStorage(RemoteManager.quietPreference) private var quietMs = RemoteCapture.defaultQuietMs
    @State private var showButtons = false
    @Environment(\.openURL) private var openURL
    private var activity: Color {
        if session.recording { return .red }
        return session.ready ? .green : .orange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                BuildInfoButton(language: language)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("RemoteTalk").font(.title2.weight(.semibold)).fixedSize()
                        Picker(language.text("界面语言", "Interface language"), selection: $session.language) {
                            Text(verbatim: "English").tag(InterfaceLanguage.english)
                            Text(verbatim: "中文").tag(InterfaceLanguage.chinese)
                        }
                        .labelsHidden().pickerStyle(.segmented).controlSize(.small).fixedSize()
                        .help(language.text("切换界面语言, 不改变语音识别语言", "Change the interface language only."))
                    }
                    HStack(spacing: 6) {
                        Circle().fill(activity).frame(width: 7, height: 7)
                        Text(session.connection.inLanguage(language)).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(language.text("检查连接", "Check Connection")) { session.checkConnection() }
            }
            if PhoneRemote.available || session.frameBytes != nil || !session.candidates.isEmpty {
                HStack {
                    if let size = session.frameBytes {
                        Text(language.text("ATVV 1.0 · 16 kHz · \(size) 字节/帧", "ATVV 1.0 · 16 kHz · \(size) bytes/frame"))
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button(language.text("更换遥控器", "Switch Remote")) { session.chooseAnother() }
                            .disabled(session.recording || session.busy)
                    } else {
                        if !session.candidates.isEmpty {
                            Menu(language.text("选择遥控器", "Choose Remote")) {
                                ForEach(Array(session.candidates.enumerated()), id: \.offset) { index, name in
                                    let title = name == "ATVV 遥控器" ? language.text(name, "ATVV remote") : name
                                    Button("\(index + 1). \(title)") { session.selectRemote(index) }
                                }
                            }
                            Spacer()
                        }
                    }
                    if PhoneRemote.available {
                        PhoneButton(phone: session.phone, language: language,
                                    suggestPhone: session.frameBytes == nil && session.candidates.isEmpty)
                    }
                }
            }
            HStack {
                Text(language.text("松键后等待", "Wait after release"))
                Slider(value: Binding(get: { Double(RemoteCapture.validQuietMs(quietMs)) },
                                      set: { quietMs = Int($0.rounded()) }),
                       in: Double(RemoteCapture.quietRange.lowerBound)...Double(RemoteCapture.quietRange.upperBound),
                       step: 10)
                    .accessibilityLabel(language.text("松键后等待", "Wait after release"))
                Text(language.text("\(RemoteCapture.validQuietMs(quietMs)) 毫秒", "\(RemoteCapture.validQuietMs(quietMs)) ms")).monospacedDigit()
                Button(language.text("恢复默认", "Reset")) { quietMs = RemoteCapture.defaultQuietMs }
                    .disabled(quietMs == RemoteCapture.defaultQuietMs)
            }
            .disabled(session.recording)
            .help(language.text("松键后, 连续这么久没收到新音频才结束录音. 最多等待 1.2 秒. 调大可以补收迟到的音频, 出字也会慢一些.", "After release, wait this long for more audio, up to 1.2 seconds total. Longer waits can catch late audio but delay transcription."))
            HStack {
                if let error = session.buttonError {
                    Text(error.inLanguage(language)).font(.callout).foregroundStyle(.orange)
                } else if session.isChromecast {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.canSendWithOK
                             ? language.text("Chromecast · 中间键已映射为回车", "Chromecast · Center button sends Return")
                             : language.text("Chromecast · 聚焦终端后启用按键", "Chromecast · Focus a terminal to enable shortcuts"))
                        let summary = [RemoteButton.home, .back, .menu].map { button in
                            "\(button.label(in: language, compact: true, chromecast: true)) = \(session.buttons[button].label(in: language))"
                        }
                        Text(summary.joined(separator: " · "))
                    }.font(.callout).foregroundStyle(.secondary)
                } else if session.ready && !session.hasEditProfile {
                    Text(language.text("通用语音模式, 保留遥控器原有按键", "Voice only. The remote keeps its usual button actions.")).font(.callout).foregroundStyle(.secondary)
                } else {
                    let summary = [RemoteButton.home, .back, .menu].map { button in
                        "\(button.label(in: language, compact: true)) = \(session.buttons[button].label(in: language))"
                    }
                    Text(summary.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(language.text("按键设置", "Buttons")) { showButtons = true }
                    .disabled(session.busy || session.recording)
                    .sheet(isPresented: $showButtons, onDismiss: session.stopButtonTest) {
                        ButtonSettingsEditor(session: session)
                    }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if session.busy { ProgressView().controlSize(.small) }
                    Text(session.message.inLanguage(language)).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if session.received > 0 {
                        Text(String(format: language.text("%.1f 秒 (补收 %d 毫秒)", "%.1f s (+%d ms late)"), Double(session.received) / 1000, session.lateMs))
                            .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                TextEditor(text: $session.lastDraft)
                    .scrollContentBackground(.hidden).font(.body).padding(9).frame(height: 96)
                    .background(.background, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(.quaternary))
                HStack {
                    if session.canSendWithOK {
                        Text(language.text("终端内按 OK 发送", "Press OK to send in the terminal"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(language.text("复制草稿", "Copy Draft")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(session.lastDraft, forType: .string)
                    }.disabled(session.lastDraft.isEmpty)
                }
                ReplayControls(session: session, language: language, replay: session.replay, discardedMs: session.discardedMs)
            }
            Divider()
            if !session.trusted {
                HStack {
                    Text(language.text("允许辅助功能后, 可直接输入终端.", "Allow Accessibility to type in the terminal.")).font(.callout)
                    Spacer()
                    Button(language.text("打开辅助功能", "Open Accessibility")) {
                        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
                        openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            } else if session.needsInputPermission {
                HStack {
                    Text(language.text("允许输入监控后, 返回这里会自动检查.", "Enable Input Monitoring, then return to recheck.")).font(.callout)
                    Spacer()
                    Button(language.text("打开输入监控", "Open Input Monitoring")) {
                        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeUnknown {
                            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
                        } else {
                            openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                        }
                    }
                }
            } else if session.shortcutError {
                Text(language.text("终端快捷键设置失败, 请检查遥控器连接或已有键位映射.", "Terminal shortcuts failed. Check the remote connection and existing key mappings.")).foregroundStyle(.orange)
            } else if session.hasEditProfile && !session.keyReady {
                Text(language.text("语音键可能同时触发 F5. 请唤醒遥控器后点检查连接.", "The voice button may also trigger F5. Wake your remote and click Check Connection.")).foregroundStyle(.orange)
            }
            HStack {
                let speechName = language.speechName(OnDevice.localLocale)
                LocalSpeechStatus(model: session.developerModel, language: language, speechName: speechName)
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(language.text("退出", "Quit")) { NSApp.terminate(nil) }
            }
        }
        .padding(22).frame(width: 550)
        .environment(\.locale, language.locale)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            session.checkKeys()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let menuBar = MenuBar()
    private var panel: NSWindow!
    private var historyPanel: NSPanel?
    private var session: Session!

    func applicationDidFinishLaunching(_ notification: Notification) {
        startSession()
    }

    private func startSession() {
        session = Session()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(frontAppChanged(_:)), name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake(_:)), name: NSWorkspace.didWakeNotification, object: nil
        )
        let controller = NSHostingController(rootView: ControlPanel(session: session))
        controller.sizingOptions = [.preferredContentSize]
        panel = NSWindow(contentViewController: controller)
        panel.styleMask = [.titled, .closable]
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.title = BuildInfo.current.title
        panel.center()
        session.reveal = { [weak self] in self?.show() }
        session.showHistory = { [weak self] in self?.openHistory() }
        menuBar.observe(session)
        menuBar.item.button?.target = self
        menuBar.item.button?.action = #selector(show)
        show()
    }

    private func openHistory() {
        if historyPanel == nil {
            let controller = NSHostingController(rootView: HistoryView(session: session, replay: session.historyReplay))
            controller.sizingOptions = [.preferredContentSize]
            // A click on Insert must leave the chosen terminal in the foreground.
            let window = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            window.contentViewController = controller
            window.delegate = self
            window.isReleasedWhenClosed = false
            window.becomesKeyOnlyIfNeeded = true
            window.hidesOnDeactivate = false
            window.level = .floating
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.center()
            historyPanel = window
        }
        historyPanel?.title = session.language.text("语音历史", "Dictation History")
        historyPanel?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === historyPanel else { return }
        session.historyReplay.clear()
        session.historyStatus = nil
        historyPanel = nil
    }

    @objc private func frontAppChanged(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        session.frontAppChanged(to: app?.processIdentifier)
    }

    @objc private func didWake(_ notification: Notification) {
        session.wake()
    }

    @objc func show() {
        // The terminal must keep keyboard focus when showing a draft or error.
        panel.orderFrontRegardless()
    }

    func applicationWillTerminate(_ notification: Notification) { session?.finish() }
}
