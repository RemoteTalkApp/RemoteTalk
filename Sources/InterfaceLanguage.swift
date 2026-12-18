import Foundation

enum InterfaceLanguage: String {
    case chinese = "zh-Hans"
    case english = "en"

    static let preference = "interfaceLanguage"

    static func resolve(_ saved: String?) -> Self {
        saved.flatMap(Self.init(rawValue:)) ?? .english
    }

    static var current: Self {
        resolve(UserDefaults.standard.string(forKey: preference))
    }

    var locale: Locale { Locale(identifier: rawValue) }

    func text(_ chinese: String, _ english: String) -> String {
        self == .chinese ? chinese : english
    }

    func speechName(_ speech: Locale?) -> String {
        guard let speech else { return text("本机不支持当前语言", "Language unavailable") }
        return locale.localizedString(forIdentifier: speech.identifier) ?? speech.identifier
    }
}

// Keep both renderings for status messages that can outlive a language switch.
struct InterfaceMessage: Equatable {
    let chinese: String
    let english: String

    init(_ chinese: String, _ english: String) {
        self.chinese = chinese
        self.english = english
    }

    init(error: Error) {
        if let voice = error as? VoiceError {
            self = voice.message
        } else {
            let detail = error.localizedDescription
            self.init(detail, detail)
        }
    }

    func inLanguage(_ language: InterfaceLanguage) -> String {
        language.text(chinese, english)
    }
}
