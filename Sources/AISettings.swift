import Foundation

// Never forward credentials, audio or transcripts to a redirected destination.
final class NoAIRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// The file contains routing and credential sources only. Credentials stay outside it.
struct AISettings: Codable, Equatable, Identifiable {
    var id: String { endpoint }
    enum KeySource: String, Codable { case environment, keychain }
    var endpoint = DeepSeekASR.endpoint
    var model = ""
    var keySource = KeySource.environment

    static let file = URL.applicationSupportDirectory
        .appending(path: "RemoteTalk/ai.json", directoryHint: .notDirectory)

    var isDeepSeek: Bool { endpoint.hasPrefix("https://api.deepseek.com/") }
    var account: String { isDeepSeek ? "deepseek" : "asr:" + endpoint }

    func validatedURL() throws -> URL {
        guard let url = URL(string: endpoint, encodingInvalidCharacters: false),
              url.scheme == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              !url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty,
              !endpoint.contains("\\"), url.port.map({ (1...65535).contains($0) }) ?? true else {
            throw VoiceError("请填写完整 HTTPS 语音识别地址, 不含用户名, 密钥或查询参数", "Enter a full HTTPS transcription URL without credentials or query parameters.")
        }
        let path = url.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !["chat/completions", "completions", "audio/speech", "responses", "embeddings", "tts"]
            .contains(where: { path == $0 || path.hasSuffix("/" + $0) }) else {
            throw VoiceError("必须使用 ASR 语音转文字接口, 请检查地址", "Use a speech-to-text (ASR) endpoint.")
        }
        guard model.isEmpty || model.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9._:/-]{0,127}/#) != nil else {
            throw VoiceError("请检查 ASR 模型名称, 不能包含空格或换行", "The model name cannot contain spaces or line breaks.")
        }
        guard keySource != .environment || isDeepSeek else {
            throw VoiceError("自定义接口请使用该地址专属的 API Key", "Enter a dedicated API key for this endpoint.")
        }
        return url
    }

    func validate() throws { _ = try validatedURL() }

    static func load(from url: URL = file) throws -> Self {
        let settings: Self
        do {
            let data = try Data(contentsOf: url)
            let decoder = JSONDecoder()
            if let legacy = try? decoder.decode(DeepSeekASR.Legacy.self, from: data) {
                settings = try legacy.migrated()
            } else {
                settings = try decoder.decode(Self.self, from: data)
            }
        } catch CocoaError.fileReadNoSuchFile {
            return Self()
        } catch {
            throw VoiceError("无法读取 ai.json, 请在 AI 设置中检查配置文件", "Cannot read ai.json. Check the file in AI Settings.")
        }
        try settings.validate()
        return settings
    }

    func save(to url: URL = file) throws {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(self).write(to: url, options: .atomic)
        } catch {
            throw VoiceError("无法写入 ai.json, 请检查配置目录的写入权限", "Cannot write ai.json. Check folder permissions.")
        }
    }
}
