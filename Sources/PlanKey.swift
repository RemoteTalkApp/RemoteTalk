import Foundation
import Security

struct PlanKey {
    let key: String
    let settings: AISettings

    static func load(_ settings: AISettings) throws -> Self {
        try settings.validate()
        let key: String
        switch settings.keySource {
        case .environment: key = try environmentKey()
        case .keychain: key = try storedKey(for: settings)
        }
        return Self(key: try validated(key), settings: settings)
    }

    static func validated(_ key: String) throws -> String {
        guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw VoiceError("请在 AI 设置中检查 AI ASR 密钥, 密钥不能包含空格或换行", "Check the API key in AI Settings. Remove any spaces or line breaks.")
        }
        return key
    }

    private static func query(_ settings: AISettings) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "local.remotetalk.mac.ai",
         kSecAttrAccount as String: settings.account]
    }

    static func storedKey(for settings: AISettings) throws -> String {
        var lookup = query(settings)
        lookup[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &item)
        if status == errSecItemNotFound { throw VoiceError("请先在 AI 设置中填写 AI ASR 密钥", "Enter the API key in AI Settings first.") }
        guard status == errSecSuccess, let data = item as? Data, let key = String(data: data, encoding: .utf8) else {
            throw VoiceError("无法从钥匙串读取 AI ASR 密钥, 请检查授权", "Could not read the API key. Check Keychain access.")
        }
        return key
    }

    static func store(_ key: String, for settings: AISettings) throws {
        try settings.validate()
        let data = Data(try validated(key).utf8)
        var item = query(settings)
        let change = [kSecValueData as String: data]
        var status = SecItemUpdate(item as CFDictionary, change as CFDictionary)
        if status == errSecItemNotFound {
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = InterfaceLanguage.current.text("RemoteTalk · AI ASR 密钥", "RemoteTalk · AI ASR key")
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw VoiceError("无法保存 AI ASR 密钥, 请检查钥匙串授权", "Could not save the API key. Check Keychain access.") }
    }

    // The DeepSeek environment secret is never looked up for a custom destination.
    private static func environmentKey() throws -> String {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/zsh")
        let command = #"print -rn -- "REMOTE_TALK_KEY=$DS_APIKEY""#
        shell.arguments = ["-ic", "set +x\n" + command]
        let pipe = Pipe()
        shell.standardInput = FileHandle.nullDevice
        shell.standardOutput = pipe
        shell.standardError = FileHandle.nullDevice
        try shell.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        shell.waitUntilExit()
        guard shell.terminationStatus == 0, let output = String(data: data, encoding: .utf8),
              let range = output.range(of: "REMOTE_TALK_KEY=", options: .backwards) else {
            throw VoiceError("未找到 AI ASR 密钥, 请打开 AI 设置或检查 .zshrc", "API key missing. Check AI Settings or .zshrc.")
        }
        return String(output[range.upperBound...])
    }
}
