import SwiftUI

struct ButtonSettingsEditor: View {
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss
    private var language: InterfaceLanguage { session.language }
    @State private var preview = RemoteProfile.xiaomi
    @State private var selected = RemoteKey.center
    @State private var draft = ButtonSettings()
    @State private var holdDelay = SessionNavigation.defaultDelay
    @State private var saveError: InterfaceMessage?
    @State private var testFailed = false

    private var profile: RemoteProfile { session.buttonProfile ?? preview }
    private var device: some View {
        VStack(spacing: 0) {
            if session.buttonProfile == nil {
                Picker(language.text("预览", "Preview"), selection: $preview) {
                    ForEach(RemoteProfile.allCases.filter { $0 != .generic }, id: \.self) { model in
                        Text(model.diagramTitle(language)).tag(model)
                    }
                }.fixedSize()
            } else {
                HStack(spacing: 7) {
                    Circle().fill(.green).frame(width: 7, height: 7)
                    Text(profile.diagramTitle(language)).font(.headline)
                }
            }
            Spacer()
            RemoteDiagram(profile: profile, language: language, settings: draft,
                          pressed: session.testKey, selected: $selected)
            Spacer()
            HStack(spacing: 10) {
                ForEach([RemoteKey.Role.voice, .send, .navigation, .editing, .native], id: \.self) { role in
                    HStack(spacing: 4) {
                        Circle().fill(role.color).frame(width: 7, height: 7)
                        Text(role.label(language)).font(.caption)
                    }
                }
            }
        }
        .padding(.vertical, 17)
        .frame(width: 314)
        .background(.teal.opacity(0.065), in: RoundedRectangle(cornerRadius: 18))
    }

    private var tap: String {
        switch selected {
        case .center: return language.text("回车发送", "Send Return")
        case .direction: return language.text("移动光标", "Move cursor")
        case .voice: return language.text("按住说话, 松开识别", "Hold to speak, release to transcribe")
        case .mapped(let button): return draft[button].label(in: language)
        }
    }

    private var hold: String? {
        guard holdDelay > 0 else { return nil }
        switch selected {
        case .direction(.left): return language.text("上一个标签页", "Previous tab")
        case .direction(.right): return language.text("下一个标签页", "Next tab")
        case .direction(.up): return language.text("上一个分屏", "Previous pane")
        case .direction(.down): return language.text("下一个分屏", "Next pane")
        default: return nil
        }
    }

    private var detail: some View {
        let color = selected.role(draft).color
        return HStack(spacing: 12) {
            Image(systemName: selected.symbol(profile)).font(.title2)
                .foregroundStyle(color).frame(width: 38, height: 38)
                .background(color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(selected.name(language, profile)).font(.headline)
                if case .mapped(let button) = selected {
                    Picker(language.text("按键功能", "Action"), selection: $draft[button]) {
                        ForEach(ButtonAction.allCases, id: \.self) { action in
                            Text(action.label(in: language)).tag(action)
                        }
                    }.labelsHidden()
                } else if let hold {
                    Text(language.text("短按  ·  ", "Tap  ·  ") + tap)
                    Text(language.text("长按  ·  ", "Hold  ·  ") + hold)
                } else { Text(tap) }
            }.font(.callout)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 13).frame(height: 82)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.18)))
    }

    private var mappingList: some View {
        VStack(spacing: 1) {
            ForEach(profile.editableButtons, id: \.self) { button in
                let key = RemoteKey.mapped(button)
                Button { selected = key } label: {
                    HStack(spacing: 8) {
                        Image(systemName: key.symbol(profile)).frame(width: 19).foregroundStyle(key.role(draft).color)
                        Text(key.name(language, profile))
                        Spacer()
                        Text(draft[button].label(in: language)).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 8).frame(height: 27).contentShape(Rectangle())
                    .background(selected == key ? key.role(draft).color.opacity(0.12) : .clear,
                                in: RoundedRectangle(cornerRadius: 7))
                }.buttonStyle(.plain)
            }
        }
    }

    private var instructions: String {
        if session.testingButtons {
            return language.text("按图中按键查看高亮. 测试时不向终端输入, 语音不转写.",
                                 "Press a shown key to light it up. Terminal input and transcription are paused.")
        }
        if profile == .generic {
            return language.text("仅支持语音. 其他按键保留原功能.", "Voice only. Other buttons keep their original functions.")
        }
        if session.buttonProfile == nil {
            return language.text("离线预览. 可编辑映射, 连接遥控器后可测试.", "Offline preview. Edit mappings here or connect a remote to test.")
        }
        return language.text("点图中按键查看功能, 或选择下方按键修改映射.", "Select a key on the diagram or a row below to edit its action.")
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(language.text("按键设置", "Remote Buttons")).font(.title2.bold())
                Spacer()
                Toggle(language.text("测试按键", "Test keys"), isOn: Binding(
                    get: { session.testingButtons },
                    set: { enabled in
                        if enabled { testFailed = !session.startButtonTest() }
                        else { session.stopButtonTest() }
                    }))
                    .toggleStyle(.switch).controlSize(.small)
                    .disabled(session.buttonProfile == nil || profile == .generic ||
                              (!session.testingButtons && (session.busy || session.recording)))
            }
            Text(instructions).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).frame(minHeight: 34, alignment: .topLeading)
            detail
            if profile != .generic {
                mappingList
                Text(language.text("仅在终端内生效. 两款遥控器共用 Home 和返回, 菜单对应静音.",
                                   "Terminal only. Home and Back are shared. Menu also controls Mute."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Divider()
                Picker(language.text("iTerm2 长按时长", "iTerm2 hold duration"), selection: $holdDelay) {
                    ForEach(SessionNavigation.delays, id: \.self) { ms in
                        Text(ms == 0 ? language.text("关闭", "Off") : language.text("\(ms) 毫秒", "\(ms) ms")).tag(ms)
                    }
                }
                Text(holdDelay == 0
                     ? language.text("长按已关闭, 方向键保持连续移动.", "Holds off. Arrows repeat to move the cursor.")
                     : language.text("长按左右切换标签页, 上下切换分屏.", "Hold Left/Right for tabs or Up/Down for panes."))
                    .font(.caption).foregroundStyle(.secondary)
            } else { Spacer() }
        }.padding(.vertical, 4)
    }

    private func close() {
        // macOS can defer sheet disappearance while the terminal has focus.
        session.stopButtonTest()
        dismiss()
    }

    private var footer: some View {
        HStack {
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([ButtonSettings.file])
            } label: { Label("buttons.json", systemImage: "folder") }
                .help(language.text("在 Finder 中显示 buttons.json", "Show buttons.json in Finder"))
            Button(language.text("重新读取", "Reload")) {
                session.reloadButtons()
                if session.buttonError == nil { draft = session.buttons }
                saveError = nil
            }.help(language.text("立即应用文件中的设置", "Apply settings from the file immediately"))
            Spacer()
            Button(language.text("恢复默认", "Restore Defaults")) {
                let defaults = ButtonSettings()
                for button in profile.editableButtons { draft[button] = defaults[button] }
                holdDelay = SessionNavigation.defaultDelay
            }.disabled(profile == .generic)
            Button(language.text("取消", "Cancel")) { close() }.keyboardShortcut(.cancelAction)
            Button(language.text("保存", "Save")) {
                do {
                    try session.saveButtons(draft)
                    session.saveNavigationDelay(holdDelay)
                    close()
                } catch { saveError = InterfaceMessage(error: error) }
            }.keyboardShortcut(.defaultAction).disabled(session.buttonError != nil || profile == .generic)
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 20) {
                device
                options.frame(width: 304)
            }.frame(height: profile == .generic ? 230 : 474)
            if let error = saveError ?? session.buttonError {
                Text(error.inLanguage(language)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            footer
        }
        .padding(20).frame(width: 678)
        .onAppear {
            draft = session.buttons
            holdDelay = session.navigationDelay
            selected = profile == .generic ? .voice : .center
        }
        .onChange(of: session.buttonProfile, initial: true) {
            if let current = session.buttonProfile, current != .generic { preview = current }
        }
        .onChange(of: profile) {
            selected = profile == .generic ? .voice : .center
            testFailed = false
        }
        .onReceive(session.$testKey) { key in if let key { selected = key } }
        .alert(language.text("无法启动按键测试", "Cannot start key test"), isPresented: $testFailed) {
            Button("OK") {}
        } message: {
            Text(language.text("请检查辅助功能和输入监控权限, 确认只连接了一只匹配的遥控器, 且按键没有映射冲突.",
                               "Check Accessibility and Input Monitoring, connect one matching remote and check for conflicting key mappings."))
        }
    }
}
