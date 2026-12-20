import SwiftUI

struct LocalSpeechStatus: View {
    @Binding var engine: LocalEngine
    @State private var fastAvailable = false
    @ObservedObject var model: LocalSpeechModel
    let language: InterfaceLanguage
    let speechName: String

    var body: some View {
        Group {
            if fastAvailable {
                Menu {
                    Picker(language.text("本地识别", "On-device recognition"), selection: Binding(
                        get: { engine == .fast }, set: { engine = $0 ? .fast : .vocabulary })) {
                        Text(language.text("开发词汇 (默认)", "Developer vocabulary (default)")).tag(false)
                        Text(language.text("快速识别 (实验性)", "Fast transcription (experimental)")).tag(true)
                    }
                    Text(language.text("快速模式仅使用词表提示, 技术词可能识别不准.",
                                       "Fast mode uses hints only and may miss technical terms."))
                } label: {
                    switch engine {
                    case .fast: Text(language.text("本地识别 · 快速", "On device · Fast"))
                    case .fallback: Text(language.text("已回退到本地词汇", "Local vocabulary fallback"))
                    case .vocabulary: vocabularyStatus
                    }
                }.menuStyle(.borderlessButton).lineLimit(1)
            } else {
                vocabularyStatus
            }
        }.task {
            let installed = await LocalEngine.installedLocale(for: OnDevice.localLocale)
            guard !Task.isCancelled else { return }
            fastAvailable = installed != nil
            if !fastAvailable { engine = .vocabulary }
        }
    }

    @ViewBuilder private var vocabularyStatus: some View {
        switch model.state {
        case .standard:
            Text(language.text("本地识别 · \(speechName)", "On device · \(speechName)"))
        case .preparing:
            Text(language.text("本地识别 · 正在准备词汇", "On device · Updating vocabulary"))
        case .ready:
            Text(model.terms == OnDevice.developerTerms
                 ? language.text("本地识别 · 开发词汇已就绪", "On device · Developer terms ready")
                 : language.text("本地识别 · 项目词汇已就绪", "On device · Project terms ready"))
                .help(speechName)
        case .hintsOnly:
            Text(language.text("本地识别 · 仅使用词表提示", "On device · Hints only"))
                .help(language.text("定制模型不可用, 仍在本地识别.", "Custom model unavailable. Recognition stays on this Mac."))
        }
    }
}
