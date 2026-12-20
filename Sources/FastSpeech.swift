import AVFoundation
import Speech

// Keep the developer language model as the default. SpeechTranscriber uses
// contextual hints but cannot load our compiled SFSpeechLanguageModel.
enum LocalEngine {
    case vocabulary, fast, fallback

    // Do not type an incomplete final segment if cancellation ends the stream quietly.
    static func finishedText(_ output: String, timedOut: Bool) -> String? {
        guard !timedOut else { return nil }
        return Draft.clean(output.replacingOccurrences(of: #" +(?=[，。！？；：])"#,
                                                      with: "", options: .regularExpression))
    }

    static func installedLocale(for preferred: Locale?) async -> Locale? {
        #if compiler(>=6.2)
        if #available(macOS 26, *), let preferred, SpeechTranscriber.isAvailable,
           let locale = await SpeechTranscriber.supportedLocale(equivalentTo: preferred),
           await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == locale.identifier }) {
            return locale
        }
        #endif
        return nil
    }

    static func transcript(_ data: Data, locale: Locale, terms: [String]) async throws -> String? {
        #if compiler(>=6.2)
        if #available(macOS 26, *), let installed = await installedLocale(for: locale) {
            return try await analyze(data, locale: installed, terms: terms)
        }
        #endif
        return nil
    }

    #if compiler(>=6.2)
    @available(macOS 26, *)
    private static func analyze(_ data: Data, locale: Locale, terms: [String]) async throws -> String? {
        let module = SpeechTranscriber(locale: locale, preset: .transcription)
        // Without detection the transcriber can turn silence into words.
        let modules: [any SpeechModule] = [module, SpeechDetector()]
        let input = try OnDevice.recognitionBuffer(data)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: modules, considering: input.format), format == input.format else { return nil }

        let analyzer = SpeechAnalyzer(modules: modules)
        let context = AnalysisContext()
        context.contextualStrings = [.general: OnDevice.hints(terms, chinese: locale.language.languageCode == "zh")]
        let (stream, source) = AsyncStream<AnalyzerInput>.makeStream()
        source.yield(AnalyzerInput(buffer: input))
        source.finish()

        let timeout = Task {
            do { try await Task.sleep(for: .seconds(10)) } catch { return false }
            await analyzer.cancelAndFinishNow()
            return true
        }
        defer { timeout.cancel() }
        let results = Task {
            var text = ""
            for try await result in module.results where result.isFinal {
                text += String(result.text.characters)
            }
            return text
        }
        do {
            try await analyzer.setContext(context)
            try await analyzer.start(inputSequence: stream)
            try await analyzer.finalizeAndFinishThroughEndOfInput()
            let output = try await results.value
            try Task.checkCancellation()
            timeout.cancel()
            return finishedText(output, timedOut: await timeout.value)
        } catch {
            results.cancel()
            await analyzer.cancelAndFinishNow()
            throw error
        }
    }
    #endif
}
