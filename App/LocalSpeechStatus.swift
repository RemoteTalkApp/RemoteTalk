import SwiftUI

struct LocalSpeechStatus: View {
    @ObservedObject var model: LocalSpeechModel
    let language: InterfaceLanguage
    let speechName: String

    var body: some View {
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
