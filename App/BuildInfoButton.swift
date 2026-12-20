import SwiftUI

struct BuildInfoButton: View {
    let language: InterfaceLanguage
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(nsImage: NSImage.remoteTalkLogo)
                .resizable().frame(width: 52, height: 52).padding(-5)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(language.text("关于 RemoteTalk", "About RemoteTalk"))
        .help(language.text("查看版本和 Git 提交", "Show version and Git revision"))
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: BuildInfo.current.title).font(.headline)
                Text(verbatim: "Git " + BuildInfo.current.revision).monospaced().textSelection(.enabled)
                Button(language.text("复制版本信息", "Copy version info")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(BuildInfo.current.description, forType: .string)
                    showing = false
                }
            }
            .padding(16).fixedSize()
        }
    }
}
