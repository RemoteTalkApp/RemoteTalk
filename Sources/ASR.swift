import Foundation

struct VoiceError: LocalizedError {
    let message: InterfaceMessage
    var errorDescription: String? { message.inLanguage(.current) }

    init(_ chinese: String, _ english: String) {
        message = InterfaceMessage(chinese, english)
    }
}

struct AIASR {
    let key: String
    var settings = AISettings()

    func request(_ pcm: Data, boundary: String = UUID().uuidString) throws -> URLRequest {
        let url = try settings.validatedURL()
        let token = try PlanKey.validated(key)
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var body = Data("--\(boundary)\r\n".utf8)
        if !settings.model.isEmpty {
            body.append(contentsOf: "Content-Disposition: form-data; name=\"model\"\r\n\r\n\(settings.model)\r\n--\(boundary)\r\n".utf8)
        }
        body.append(contentsOf: "Content-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n".utf8)
        body.append(contentsOf: "Content-Type: audio/wav\r\n\r\n".utf8)
        body.append(try RemoteWAV.encode(pcm))
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        request.httpBody = body
        return request
    }

    static func result(_ data: Data, status: Int) throws -> String {
        switch status {
        case 200:
            struct Transcript: Decodable { let text: String }
            guard let response = try? JSONDecoder().decode(Transcript.self, from: data) else {
                throw VoiceError("请检查 ASR 接口, 需要返回带 text 字段的 JSON", "The ASR service must return JSON with a text field.")
            }
            return response.text
        case 400, 404, 415, 422: throw VoiceError("请检查 ASR 接口地址, 模型和 WAV 上传格式 (HTTP \(status))", "Check the ASR endpoint, model, and WAV upload format (HTTP \(status)).")
        case 401, 403: throw VoiceError("AI ASR 授权失败, 请在 AI 设置中检查密钥", "AI ASR authorization failed. Check the key in AI Settings.")
        case 402: throw VoiceError("请检查 AI ASR 账户余额", "Check your AI ASR balance.")
        case 429: throw VoiceError("AI ASR 请求过多, 请稍后再试", "Too many AI ASR requests. Try again later.")
        default: throw VoiceError("AI ASR 识别失败 (HTTP \(status))", "AI ASR failed (HTTP \(status)).")
        }
    }

    func recognize(_ pcm: Data) async throws -> String {
        let (data, status) = try await Self.perform(request(pcm))
        return try Self.result(data, status: status)
    }

    static func perform(_ request: URLRequest) async throws -> (Data, Int) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config, delegate: NoAIRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw VoiceError("AI ASR 未返回 HTTP 响应", "No HTTP response from AI ASR.") }
        return (data, http.statusCode)
    }
}
