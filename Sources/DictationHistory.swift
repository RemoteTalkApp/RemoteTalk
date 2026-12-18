import Foundation

// Session-only snapshots. Nothing here is serialized or read from the terminal.
struct DictationHistory {
    struct Retry {
        let text: String
        let usingAI: Bool
    }

    struct Entry: Identifiable {
        let id: UUID
        let date = Date()
        let usingAI: Bool
        let transcript: String?
        let draft: String?
        var audio: Data?
        var retry: Retry?
    }

    static let limits = [5, 10, 20]
    private(set) var limit = 0
    private(set) var keepAudio = false
    private(set) var entries: [Entry] = []

    mutating func setLimit(_ count: Int) {
        limit = Self.limits.contains(count) ? count : 0
        if limit == 0 { keepAudio = false }
        if entries.count > limit { entries.removeLast(entries.count - limit) }
    }

    mutating func setKeepAudio(_ enabled: Bool) {
        keepAudio = limit > 0 && enabled
        if !keepAudio {
            for index in entries.indices { entries[index].audio = nil }
            entries.removeAll { $0.draft == nil && $0.retry == nil }
        }
    }

    mutating func add(id: UUID, transcript: String?, draft: String?, audio: Data, usingAI: Bool) {
        guard limit > 0 else { return }
        let text = draft.flatMap(Draft.clean)
        let clip = keepAudio && !audio.isEmpty ? audio : nil
        guard text != nil || clip != nil else { return }
        entries.insert(Entry(id: id, usingAI: usingAI, transcript: transcript.flatMap(Draft.clean),
                             draft: text, audio: clip), at: 0)
        if entries.count > limit { entries.removeLast() }
    }

    mutating func setRetry(_ result: String, usingAI: Bool, for id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }), entries[index].audio != nil,
              let text = Draft.clean(result) else { return }
        entries[index].retry = Retry(text: text, usingAI: usingAI)
    }

    mutating func clearAudio(for id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].audio = nil
        if entries[index].draft == nil && entries[index].retry == nil { entries.remove(at: index) }
    }

    mutating func remove(_ id: UUID) { entries.removeAll { $0.id == id } }
    mutating func clear() { entries.removeAll() }
}
