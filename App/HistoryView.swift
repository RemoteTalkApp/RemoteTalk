import SwiftUI

struct HistoryView: View {
    @ObservedObject var session: Session
    @ObservedObject var replay: AudioReplay
    @State private var selection: UUID?
    @State private var upload: Upload?
    @State private var confirmClear = false

    private struct Upload: Identifiable {
        let id: UUID
        let endpoint: String
    }

    private var language: InterfaceLanguage { session.language }
    private var history: DictationHistory { session.history }
    private var locked: Bool { session.recording || session.busy }
    private var selected: DictationHistory.Entry? {
        history.entries.first { $0.id == selection } ?? history.entries.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(language.text("语音历史", "Dictation History"), systemImage: "clock.arrow.circlepath")
                    .font(.title2.weight(.semibold))
                Spacer()
                Picker(language.text("保留", "Keep"), selection: Binding(get: { history.limit }, set: { limit in
                    replay.clear()
                    if limit == 0 { session.removeHistory() }
                    session.history.setLimit(limit)
                })) {
                    Text(language.text("关闭", "Off")).tag(0)
                    ForEach(DictationHistory.limits, id: \.self) { count in
                        Text(language.text("最近 \(count) 条", "Last \(count)")).tag(count)
                    }
                }.fixedSize()
                Toggle(language.text("保留录音", "Keep Audio"), isOn: Binding(get: { history.keepAudio }, set: {
                    replay.clear()
                    session.history.setKeepAudio($0)
                })).disabled(history.limit == 0)
            }.disabled(locked)
            Text(language.text("仅保留开启后的内容, 退出即清空. 缩小条数会移除旧记录, 关闭保留录音会移除历史音频.",
                               "Only new dictations are kept in memory until quit. Lowering the limit removes older entries. Turning off Keep Audio drops history audio."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            if let entry = selected {
                HStack(alignment: .top, spacing: 16) {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(history.entries) { item in
                                row(item, selected: item.id == entry.id)
                            }
                        }
                    }.frame(width: 200)
                    Divider()
                    detail(entry)
                }
            } else {
                ContentUnavailableView {
                    Label(history.limit == 0 ? language.text("历史记录已关闭", "History is off") :
                            language.text("等待下一次语音输入", "Ready for your next dictation"), systemImage: "waveform")
                } description: {
                    Text(history.limit == 0
                         ? language.text("从右上角选择保留条数. 想回放或重新识别, 请同时开启保留录音.", "Choose how many drafts to keep above. Enable Keep Audio for replay and retranscription.")
                         : language.text("识别后的草稿会出现在这里.", "Your next draft will appear here."))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Button(language.text("清空历史", "Clear History"), role: .destructive) { confirmClear = true }
                    .disabled(locked || history.entries.isEmpty)
                    .alert(language.text("清空全部历史文字和录音?", "Clear all history text and audio?"), isPresented: $confirmClear) {
                        Button(language.text("取消", "Cancel"), role: .cancel) {}
                        Button(language.text("清空", "Clear"), role: .destructive) { session.removeHistory() }
                    }
                Spacer()
                if let status = session.historyStatus {
                    Text(status.inLanguage(language)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                } else {
                    Text(language.text("要插入文字, 先点终端输入框. 不会自动发送.", "Focus a terminal before inserting. Insertion never presses Return."))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .padding(20).frame(width: 710, height: 480)
        .environment(\.locale, language.locale)
        .onChange(of: selected?.id) { _, _ in
            replay.clear()
            session.historyStatus = nil
        }
    }

    private func row(_ entry: DictationHistory.Entry, selected: Bool) -> some View {
        Button { selection = entry.id } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(entry.date, format: .dateTime.hour().minute().second()).monospacedDigit()
                    Text(entry.usingAI ? "AI ASR" : language.text("本机", "Local"))
                    Spacer()
                    if entry.audio != nil { Image(systemName: "waveform") }
                }.font(.caption).foregroundStyle(.secondary)
                Text(entry.draft ?? entry.retry?.text ?? language.text("未识别出文字", "No transcript"))
                    .lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10).background(selected ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(locked)
    }

    private func detail(_ entry: DictationHistory.Entry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let audio = entry.audio {
                    Button {
                        session.replay.stop()
                        if replay.playing { replay.clear() }
                        else { replay.replace(with: audio); replay.toggle() }
                    } label: {
                        Label(replay.playing ? language.text("停止", "Stop") : language.text("回放", "Replay"),
                              systemImage: replay.playing ? "stop.fill" : "play.fill")
                    }
                    Menu(language.text("重新识别", "Transcribe Again")) {
                        Button(language.text("本机识别", "On Device")) { session.retryHistory(entry.id) }
                        if let endpoint = session.historyEndpoint {
                            Button("AI ASR…") { upload = Upload(id: entry.id, endpoint: endpoint) }
                        }
                    }.fixedSize()
                    .help(language.text("要用 AI 重试, 先在主窗口选择 AI ASR.", "Select AI ASR in the main window to retry with AI."))
                    .alert(item: $upload) { request in
                        Alert(title: Text(language.text("上传这一段录音?", "Upload this recording?")),
                              message: Text(language.text("仅发送选中的录音以重新识别, 可能收费.\n\(request.endpoint)",
                                                          "Only this clip will be sent for transcription. Charges may apply.\n\(request.endpoint)")),
                              primaryButton: .default(Text(language.text("上传并识别", "Upload and Transcribe"))) {
                                session.retryHistory(request.id, confirmedEndpoint: request.endpoint)
                              }, secondaryButton: .cancel(Text(language.text("取消", "Cancel"))))
                    }
                    Text(String(format: "%.1f s", Double(audio.count) / 32000)).font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(language.text("此条未保留录音", "No audio saved for this entry")).foregroundStyle(.secondary)
                }
                Spacer()
                Button(language.text("移除", "Remove"), role: .destructive) { session.removeHistory(entry.id) }
            }
            if replay.failed { Text(language.text("无法回放录音", "Playback failed.")).foregroundStyle(.orange) }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let text = entry.draft {
                        version(language.text("输入草稿", "Draft"), text)
                    } else {
                        Text(language.text("首次识别没有生成草稿.", "The first attempt produced no draft."))
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let result = entry.retry {
                        let mode = result.usingAI ? "AI ASR" : language.text("本机", "On Device")
                        let same = entry.transcript == result.text ? language.text(" (与原文相同)", " (unchanged)") : ""
                        version(language.text("重新识别 · \(mode)", "Retry · \(mode)") + same, result.text)
                    }
                    if let raw = entry.transcript, raw != entry.draft, raw != entry.retry?.text {
                        version(language.text("识别原文", "Original transcript"), raw)
                    }
                }
            }.id(entry.id)
        }.disabled(locked)
    }

    private func version(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button(language.text("复制", "Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    session.historyStatus = InterfaceMessage("已复制", "Copied.")
                }
                Button(language.text("插入终端", "Insert in Terminal")) {
                    session.historyStatus = Terminal.focused()?.typeDraft(text) == true
                        ? InterfaceMessage("已插入, 请检查后再发送", "Inserted. Review before sending.")
                        : InterfaceMessage("请检查终端焦点和已输入文字, 也可复制后粘贴.", "Check the terminal focus and text, or copy and paste.")
                }
            }.controlSize(.small)
            Text(verbatim: text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).background(.background, in: RoundedRectangle(cornerRadius: 9))
    }
}
