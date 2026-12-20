import AVFoundation
import Speech

@MainActor
final class OnDevice {
    nonisolated static func match(_ preferred: String, supported: Set<Locale>) -> Locale? {
        let language = Locale.Language(identifier: preferred)
        let target = language.maximalIdentifier
        if let exact = supported.first(where: { $0.language.maximalIdentifier == target }) { return exact }
        // If the region is missing, prefer the default region for this language and script.
        let candidates = supported.filter {
            $0.language.languageCode == language.languageCode && $0.language.script == language.script
        }
        let base = Locale.Language(languageCode: language.languageCode, script: language.script)
        return candidates.first { $0.language.maximalIdentifier == base.maximalIdentifier }
            ?? candidates.sorted { $0.identifier < $1.identifier }.first
    }

    nonisolated static let localLocale = match(Locale.preferredLanguages.first ?? Locale.current.identifier,
                                               supported: SFSpeechRecognizer.supportedLocales())
    nonisolated static let developerTerms = [
        "GitHub", "GitLab", "Codex", "Claude Code", "API Key", "RemoteTalk",
        "Swift", "Java", "PostgreSQL", "Docker", "Kubernetes",
        "Session", "Basic", "Pro", "Python", "iTerm2"
    ]
    // Keep bilingual phrases out of other dictation languages.
    nonisolated static let mixedTerms = [
        "切换 Session", "Session 切换", "上一个 Session", "下一个 Session", "Session 列表",
        "Basic 版", "Pro 版", "Basic 和 Pro", "放到 Basic", "放到 Pro", "切换到 iTerm2",
        "Docker 配置", "GitHub 仓库"
    ]
    nonisolated static let context = developerTerms + mixedTerms + [
        "方向键", "方向上键", "方向下键", "向上键", "向下键",
        "音量加", "音量减", "光标上移", "光标下移", "Home 键", "换行键"
    ]
    private var job: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var continuation: CheckedContinuation<String, Error>?
    private var timeout: Task<Void, Never>?

    nonisolated static func recognitionBuffer(_ data: Data) throws -> AVAudioPCMBuffer {
        let frames = AVAudioFrameCount(data.count / 2)
        // Give the recognizer a trailing pause without keeping the microphone open.
        let silence: AVAudioFrameCount = 8_000
        guard frames > 0, let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000,
            channels: 1, interleaved: false),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames + silence),
            let ptr = buffer.int16ChannelData?[0] else { throw VoiceError("音频为空", "No audio received.") }
        buffer.frameLength = frames + silence
        _ = data.copyBytes(to: UnsafeMutableBufferPointer(start: ptr, count: Int(frames)))
        ptr.advanced(by: Int(frames)).update(repeating: 0, count: Int(silence))
        return buffer
    }

    nonisolated static func uniqueTerms(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        var selected: [String] = []
        for term in terms where seen.insert(term.lowercased()).inserted {
            selected.append(term)
            if selected.count == 100 { break }
        }
        return selected
    }

    nonisolated static func hints(_ terms: [String], chinese: Bool) -> [String] {
        uniqueTerms(terms + (chinese ? context : developerTerms))
    }

    nonisolated static func request(locale: Locale, terms: [String],
                                    model: SFSpeechLanguageModel.Configuration?) -> SFSpeechAudioBufferRecognitionRequest {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.addsPunctuation = true
        request.shouldReportPartialResults = false
        request.contextualStrings = hints(terms, chinese: locale.language.languageCode == "zh")
        request.customizedLanguageModel = model
        return request
    }

    func recognize(_ data: Data, engine: LocalEngine, onFallback: () -> Void, terms: [String] = [],
                   model: SFSpeechLanguageModel.Configuration? = nil) async throws -> String {
        guard data.contains(where: { $0 != 0 }) else {
            throw VoiceError("未收到语音, 请再试一次", "No speech received. Try again.")
        }
        if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
            _ = await withCheckedContinuation { reply in
                SFSpeechRecognizer.requestAuthorization { reply.resume(returning: $0) }
            }
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw VoiceError("请在系统设置中允许 RemoteTalk 使用语音识别", "Allow RemoteTalk to use Speech Recognition in System Settings.")
        }
        if engine == .fast, let locale = Self.localLocale {
            do {
                if let text = try await LocalEngine.transcript(data, locale: locale, terms: terms) { return text }
            } catch {
                try Task.checkCancellation()
                NSLog("RemoteTalk could not complete fast transcription. Retrying with local vocabulary.")
            }
            try Task.checkCancellation()
            onFallback()
        }
        guard let locale = Self.localLocale, let speech = SFSpeechRecognizer(locale: locale),
              speech.supportsOnDeviceRecognition else {
            throw VoiceError("本地识别不可用, 请检查听写语言包", "On-device recognition is unavailable. Check your dictation languages.")
        }
        let buffer = try Self.recognitionBuffer(data)
        recognizer = speech
        let request = Self.request(locale: locale, terms: terms, model: model)
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            job = speech.recognitionTask(with: request) { [weak self] result, error in
                let text = result?.isFinal == true ? result?.bestTranscription.formattedString : nil
                Task { @MainActor in
                    if let text { self?.finish(.success(text)) }
                    else if error != nil { self?.finish(.failure(VoiceError("未识别到语音, 请检查系统首选语言的听写语言包", "No speech recognized. Check your dictation languages."))) }
                }
            }
            request.append(buffer)
            request.endAudio()
            timeout = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                self?.finish(.failure(VoiceError("本地识别超时", "On-device recognition timed out.")))
            }
        }
    }

    private func finish(_ result: Result<String, Error>) {
        guard let pending = continuation else { return }
        continuation = nil
        timeout?.cancel()
        job?.cancel()
        job = nil
        recognizer = nil
        pending.resume(with: result)
    }
}
