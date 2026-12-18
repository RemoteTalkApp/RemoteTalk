import SwiftUI

struct CorrectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var session: Session
    private var language: InterfaceLanguage { session.language }
    @State private var enabled: Bool
    @State private var rules: [Corrections.Rule]
    @State private var query = ""
    @State private var sample = ""
    private enum Field: Hashable {
        case source(UUID), replacement(UUID)
    }
    @FocusState private var focused: Field?

    private func visible(_ rule: Corrections.Rule) -> Bool {
        focused == .source(rule.id) || focused == .replacement(rule.id) ||
            Corrections.matches(query, source: rule.source, replacement: rule.replacement)
    }

    init(session: Session) {
        self.session = session
        _enabled = State(initialValue: session.corrections.enabled)
        _rules = State(initialValue: session.corrections.rules)
    }

    var body: some View {
        let settings = Result { try Corrections(enabled: enabled, rules: rules) }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(language.text("我的词库", "Dictionary")).font(.title2.weight(.semibold))
                Spacer()
                Toggle(language.text("启用纠错", "Enable Corrections"), isOn: $enabled).toggleStyle(.switch)
            }
            HStack {
                TextField(language.text("搜索听错的写法或正确写法", "Search either spelling"), text: $query)
                Button(language.text("添加词条", "Add Entry"), systemImage: "plus") { add() }
            }
            ruleList.frame(height: 205, alignment: .top)
            Divider()
            TextField(language.text("输入一句话试试, 不会发送到终端", "Test a phrase here without typing it into the terminal"), text: $sample)
            switch settings {
            case .success(let value):
                let example = sample.isEmpty ? value.rules.first?.source ?? "" : sample
                let output = value.formattedDraft(example) ?? ""
                Text(sample.isEmpty && !example.isEmpty ? language.text("预览  \(example) → \(output)", "Preview  \(example) → \(output)") : language.text("预览  \(output)", "Preview  \(output)"))
                    .lineLimit(2).foregroundStyle(.secondary)
                footer(value, message: nil)
            case .failure(let error):
                Text(language.text("预览", "Preview")).foregroundStyle(.secondary)
                footer(nil, message: InterfaceMessage(error: error).inLanguage(language))
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(22).frame(width: 530)
    }

    private func add() {
        query = ""
        let row = Corrections.Rule("", "")
        rules.insert(row, at: 0)
        focused = .source(row.id)
    }

    private var ruleList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(language.text("听错的写法", "Misheard")).frame(width: 239, alignment: .leading)
                Text(language.text("正确写法", "Correction"))
            }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 4)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 8) {
                        if !rules.contains(where: visible) {
                            Text(rules.isEmpty ? language.text("还没有词条, 点添加词条开始", "Click Add Entry to create your first correction.") : language.text("没有匹配的词条", "No matching entries."))
                                .foregroundStyle(.secondary).padding(.top, 44)
                        }
                        ForEach($rules) { $rule in
                            if visible(rule) {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack {
                                        TextField(language.text("例如 方向剑", "e.g. deep sick"), text: $rule.source)
                                            .accessibilityLabel(language.text("听错的写法", "Misheard")).focused($focused, equals: .source(rule.id))
                                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                                        TextField(language.text("方向键", "DeepSeek"), text: $rule.replacement)
                                            .accessibilityLabel(language.text("正确写法", "Correction")).focused($focused, equals: .replacement(rule.id))
                                        Button(language.text("移除词条", "Remove Entry"), systemImage: "minus.circle") { [id = rule.id] in
                                            rules.removeAll { $0.id == id }
                                        }
                                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                                    }
                                    if !rule.context.isEmpty {
                                        Text(language.text("语境词条仅在 Pro 生效", "Context requires Pro")).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .id(rule.id)
                            }
                        }
                    }.padding(4)
                }
                .onChange(of: rules.first?.id) { _, id in
                    if let id { scroll.scrollTo(id, anchor: .top) }
                }
            }
        }
    }

    private func footer(_ settings: Corrections?, message: String?) -> some View {
        HStack {
            if let message { Text(message).foregroundStyle(.orange) }
            else { Text(enabled ? language.text("保存后对新语音生效, 词库仅保存在本机", "Saved locally. Applies to new dictation.") : language.text("纠错已关闭, 仍可保存词条", "Corrections are off. You can still save entries.")).foregroundStyle(.secondary) }
            Spacer()
            Button(language.text("取消", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(language.text("保存", "Save")) {
                guard let settings else { return }
                session.corrections = settings
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(message != nil)
        }
    }
}
