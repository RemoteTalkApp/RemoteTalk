import Combine
import Foundation
import Speech

// Keep model files alive for the lifetime of each in-flight request.
final class PreparedSpeechModel {
    private let directory: URL
    let configuration: SFSpeechLanguageModel.Configuration

    private init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        configuration = SFSpeechLanguageModel.Configuration(
            languageModel: directory.appendingPathComponent("language"),
            vocabulary: directory.appendingPathComponent("vocabulary"))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
    }

    deinit {
        // The UUID directory contains only temporary artifacts owned by this instance.
        do { try FileManager.default.removeItem(at: directory) }
        catch { NSLog("RemoteTalk could not release temporary speech model files.") }
    }

    static func prepare(locale: Locale, terms: [String]) async throws -> PreparedSpeechModel {
        let output = try PreparedSpeechModel()
        let identifier = Bundle.main.bundleIdentifier ?? "RemoteTalk"
        let priority = Set(terms + OnDevice.developerTerms + OnDevice.mixedTerms)
        let data = SFCustomLanguageModelData(locale: locale, identifier: identifier, version: UUID().uuidString) {
            for term in DeveloperVocabulary.phrases(for: locale, prioritizing: terms) {
                SFCustomLanguageModelData.PhraseCount(phrase: term, count: priority.contains(term) ? 20 : 2)
            }
        }
        let input = output.directory.appendingPathComponent("phrases")
        try await data.export(to: input)
        try Task.checkCancellation()
        try await SFSpeechLanguageModel.prepareCustomLanguageModel(for: input, clientIdentifier: identifier,
            configuration: output.configuration, ignoresCache: true)
        return output
    }
}

@MainActor
final class LocalSpeechModel: ObservableObject {
    enum State { case standard, preparing, ready, hintsOnly }
    @Published private(set) var state = State.standard
    private(set) var terms: [String] = []
    private(set) var prepared: PreparedSpeechModel?
    private var preparation: Task<Void, Never>?
    // Concurrent Apple builds for one client can lose a temporary file even
    // with distinct output directories. Serialize preparation across dictionaries.
    private static var lastPreparation: Task<Void, Never>?

    func modelForRequest() -> PreparedSpeechModel? {
        guard let prepared else { return nil }
        let config = prepared.configuration
        guard FileManager.default.isReadableFile(atPath: config.languageModel.path),
              let vocabulary = config.vocabulary, FileManager.default.isReadableFile(atPath: vocabulary.path) else {
            self.prepared = nil
            state = .hintsOnly
            return nil
        }
        return prepared
    }

    func update(_ next: [String]) {
        guard next != terms else { return }
        preparation?.cancel()
        prepared = nil
        terms = next
        guard !next.isEmpty, let locale = OnDevice.localLocale else {
            state = .standard
            return
        }
        state = .preparing
        let previous = Self.lastPreparation
        preparation = Task(priority: .utility) { [weak self] in
            // Even a cancelled task must wait its turn before releasing the next one.
            await previous?.value
            do {
                try await Task.sleep(for: .milliseconds(250))
                let model = try await PreparedSpeechModel.prepare(locale: locale, terms: next)
                guard !Task.isCancelled else { return }
                self?.prepared = model
                self?.state = .ready
            } catch {
                guard !Task.isCancelled else { return }
                self?.state = .hintsOnly
            }
        }
        Self.lastPreparation = preparation
    }
}
