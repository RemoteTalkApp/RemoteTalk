import Foundation

enum DeepSeekASR {
    static let endpoint = "https://api.deepseek.com/v1/tools/asr"

    // Version 0.4.6 stored several providers. Only retain the DeepSeek speech fields.
    struct Legacy: Decodable {
        let deepSeekSource: AISettings.KeySource
        let deepSeekURL: String

        func migrated() throws -> AISettings {
            let result = AISettings(endpoint: deepSeekURL, keySource: deepSeekSource)
            guard result.isDeepSeek else { throw VoiceError("旧版 DeepSeek 地址无效, 请检查 ai.json", "Invalid legacy DeepSeek URL. Check ai.json.") }
            return result
        }
    }
}
