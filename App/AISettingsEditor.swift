import SwiftUI

struct PolicyLinks: View {
    let language: InterfaceLanguage

    var body: some View {
        let query = language == .chinese ? "?lang=zh" : ""
        HStack(spacing: 12) {
            Link(language.text("隐私政策", "Privacy Policy"), destination: URL(string: "https://remotetalkapp.com/privacy/\(query)")!)
            Link(language.text("服务条款", "Terms of Service"), destination: URL(string: "https://remotetalkapp.com/terms/\(query)")!)
        }
        .font(.callout)
    }
}

struct AISettingsEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: Session
    private var language: InterfaceLanguage { session.language }
    @State private var original: AISettings?
    @State private var settings = AISettings()
    @State private var key = ""
    @State private var errorMessage = ""
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(language.text("AI ASR 设置", "AI ASR Settings")).font(.title2.weight(.semibold))
                Spacer()
                Button(language.text("在 Finder 中显示 ai.json", "Show ai.json in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([AISettings.file])
                }
            }
            Label(language.text("必须使用 ASR (语音转文字) 接口", "Use a speech-to-text (ASR) endpoint"), systemImage: "waveform")
                .font(.headline)
            Text(language.text("聊天和语音合成接口无法识别录音. 服务需支持通过 HTTPS 上传 WAV 文件 (file 字段), 并返回含 text 字段的 JSON.", "Chat and text-to-speech endpoints cannot transcribe audio. The service must accept a WAV file over HTTPS in the file field and return JSON with a text field."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if original != nil {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                    GridRow {
                        Text(language.text("接口地址", "Endpoint"))
                        TextField(language.text("完整的 HTTPS 语音识别地址", "Full HTTPS speech-to-text URL"), text: $settings.endpoint)
                            .autocorrectionDisabled()
                            .onChange(of: settings.endpoint) { _, _ in
                                key = ""
                                if !settings.isDeepSeek { settings.keySource = .keychain }
                            }
                    }
                    GridRow {
                        Text(language.text("ASR 模型", "ASR model"))
                        TextField(language.text("按服务要求填写, DeepSeek 默认留空", "Optional for DeepSeek. Check your service for the model name."), text: $settings.model)
                            .autocorrectionDisabled()
                    }
                    if settings.isDeepSeek {
                        GridRow {
                            Text(language.text("密钥来源", "Key source"))
                            Picker(language.text("密钥来源", "Key source"), selection: $settings.keySource) {
                                Text(language.text("环境变量", "Environment")).tag(AISettings.KeySource.environment)
                                Text(language.text("在 App 中设置", "Enter in App")).tag(AISettings.KeySource.keychain)
                            }.pickerStyle(.segmented).labelsHidden()
                        }
                    }
                    GridRow {
                        Text("API Key")
                        if settings.keySource == .keychain {
                            SecureField(language.text("输入新密钥, 留空沿用此接口已保存的密钥", "Leave blank to keep the saved key for this endpoint"), text: $key)
                        } else {
                            Text("DS_APIKEY").font(.system(.callout, design: .monospaced))
                        }
                    }
                }
                Text(language.text("密钥使用 Bearer 格式. 手动输入的密钥只存入 Mac 钥匙串. 保存后恢复当地语言, 需重新确认 AI ASR.", "Use a Bearer token. Keys entered here are stored in macOS Keychain. Saving switches back to Local Language. Select AI ASR again to use the new settings."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            PolicyLinks(language: language)
            if !errorMessage.isEmpty {
                Text(errorMessage).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if original != nil {
                    Button(language.text("恢复 DeepSeek 默认配置", "Restore DeepSeek Defaults")) {
                        settings = AISettings()
                        key = ""
                        errorMessage = ""
                    }
                } else {
                    Button(language.text("重新读取", "Reload")) { load() }
                }
                Spacer()
                Button(language.text("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(saving ? language.text("保存中", "Saving") : language.text("保存", "Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(original == nil || session.busy || session.recording)
            }
        }
        .padding(22).frame(width: language == .english ? 600 : 560).textFieldStyle(.roundedBorder)
        .disabled(saving).interactiveDismissDisabled(saving)
        .onAppear { load() }
    }

    private func load() {
        do {
            let current = try AISettings.load()
            if !FileManager.default.fileExists(atPath: AISettings.file.path) { try current.save() }
            original = current
            settings = current
            errorMessage = ""
        } catch { errorMessage = InterfaceMessage(error: error).inLanguage(language) }
    }

    private func save() {
        guard let original, !session.busy, !session.recording, !saving else { return }
        let updated = settings
        let newKey = key
        saving = true
        session.busy = true
        Task {
            defer { session.busy = false; saving = false }
            do {
                try await Task.detached {
                    try updated.validate()
                    guard try AISettings.load() == original else {
                        throw VoiceError("配置文件已被修改, 请取消并重新打开 AI 设置", "The file changed. Cancel and reopen AI Settings.")
                    }
                    if updated.keySource == .keychain {
                        if newKey.isEmpty {
                            _ = try PlanKey.storedKey(for: updated)
                        } else {
                            try PlanKey.store(newKey, for: updated)
                        }
                    }
                    try updated.save()
                }.value
                session.didSaveAISettings()
                dismiss()
            } catch { errorMessage = InterfaceMessage(error: error).inLanguage(language) }
        }
    }
}
