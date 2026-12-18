import SwiftUI

struct ButtonSettingsEditor: View {
    @ObservedObject var session: Session
    @Environment(\.dismiss) private var dismiss
    private var language: InterfaceLanguage { session.language }
    private var editable: [RemoteButton] {
        session.isChromecast ? [.home, .back, .menu] : RemoteButton.allCases
    }
    @State private var draft = ButtonSettings()
    @State private var saveError: InterfaceMessage?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(language.text("按键设置", "Remote Buttons")).font(.title2.weight(.semibold))
                Spacer()
                Button(language.text("在 Finder 中显示 buttons.json", "Show buttons.json in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([ButtonSettings.file])
                }
            }
            Text(session.isChromecast
                 ? language.text("终端内方向盘移动光标, 中间键发送. 这三项与小米共用, 静音对应小米菜单键.", "In terminals, the D-pad moves the cursor and Center sends Return. These settings are shared with Xiaomi. Mute uses Xiaomi’s Menu setting.")
                 : language.text("仅在终端内生效. 主页, 返回和菜单也用于 Chromecast 的主页, 返回和静音键.", "Terminal only. Home, Back and Menu also control Chromecast Home, Back and Mute."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                ForEach(editable, id: \.self) { button in
                    let title = button.label(in: language, chromecast: session.isChromecast)
                    GridRow {
                        Text(title)
                        Picker(title, selection: $draft[button]) {
                            ForEach(ButtonAction.allCases, id: \.self) { action in
                                Text(action.label(in: language)).tag(action)
                            }
                        }.labelsHidden()
                    }
                }
            }
            Divider()
            HStack {
                Text(language.text("手动编辑文件后, 重新读取会立即应用文件中的设置.", "After editing the file, reload to apply it immediately."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button(language.text("重新读取", "Reload")) {
                    session.reloadButtons()
                    if session.buttonError == nil { draft = session.buttons }
                    saveError = nil
                }
            }
            if let error = saveError ?? session.buttonError {
                Text(error.inLanguage(language)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(language.text("恢复默认", "Restore Defaults")) {
                    let defaults = ButtonSettings()
                    for button in editable { draft[button] = defaults[button] }
                }
                Spacer()
                Button(language.text("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(language.text("保存", "Save")) {
                    do {
                        try session.saveButtons(draft)
                        dismiss()
                    } catch {
                        saveError = InterfaceMessage(error: error)
                    }
                }.keyboardShortcut(.defaultAction).disabled(session.buttonError != nil)
            }
        }
        .padding(22).frame(width: language == .english ? 490 : 460)
        .onAppear { draft = session.buttons }
    }
}
