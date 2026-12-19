import Foundation

struct VoiceError: LocalizedError {
    let message: InterfaceMessage
    var errorDescription: String? { message.inLanguage(.current) }

    init(_ chinese: String, _ english: String) {
        message = InterfaceMessage(chinese, english)
    }
}
