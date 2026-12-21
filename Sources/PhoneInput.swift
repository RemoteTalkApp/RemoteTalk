import Foundation

/// A single approved phone owns at most one capture, recognition job or editable draft.
struct PhoneInput {
    private(set) var approved = false
    private(set) var recording = false
    private var pcm = Data()
    private(set) var pending: UUID?
    private(set) var text = ""
    private(set) var cursor = 0
    private(set) var reviewID: UUID?
    var reviewing: Bool { reviewID != nil && !recording && pending == nil }

    mutating func approve() { approved = true }
    mutating func disconnect() { self = PhoneInput() }

    mutating func cancel() {
        let wasApproved = approved
        disconnect()
        approved = wasApproved
    }

    // Abort only the current hold. The unsent draft and its insertion point survive.
    mutating func cancelCapture() {
        recording = false
        pending = nil
        pcm = Data()
    }

    mutating func start() -> Bool {
        guard approved, !recording, pending == nil else { return false }
        recording = true
        return true
    }

    mutating func append(_ chunk: Data) -> Bool {
        guard recording else { return false }
        guard !chunk.isEmpty, chunk.count.isMultiple(of: 2), chunk.count <= 60 * 32_000 - pcm.count else {
            cancelCapture()
            return false
        }
        pcm.append(chunk)
        return true
    }

    mutating func finish() -> (id: UUID, pcm: Data)? {
        guard recording else { return nil }
        defer { pcm = Data() }
        recording = false
        guard pcm.count >= 3200 else { return nil }
        let id = UUID()
        pending = id
        return (id, pcm)
    }

    mutating func review(_ draft: String, id: UUID) -> Bool {
        guard pending == id, let line = Draft.clean(draft),
              text.utf8.count + line.utf8.count <= 8192 else { return false }
        let prefix = String(text.prefix(cursor)) + line
        text = prefix + String(text.dropFirst(cursor))
        cursor = min(prefix.count, text.count)
        pending = nil
        reviewID = id
        return true
    }

    // Textarea selection offsets use UTF-16. Remote buttons operate on whole characters.
    mutating func replaceDraft(_ value: String, cursorUTF16: Int, id: UUID) -> Bool {
        guard approved, reviewing, reviewID == id, value.utf8.count <= 8192,
              value.unicodeScalars.allSatisfy({ scalar in
                  switch scalar.value {
                  case 0...9, 11...31, 127...159, 0x2028, 0x2029: return false
                  default: return true
                  }
              }),
              (0...value.utf16.count).contains(cursorUTF16),
              let point = String.Index(value.utf16.index(value.utf16.startIndex, offsetBy: cursorUTF16), within: value)
        else { return false }
        text = value
        cursor = value.distance(from: value.startIndex, to: point)
        return true
    }

    mutating func edit(_ key: String) {
        guard reviewing else { return }
        let index = text.index(text.startIndex, offsetBy: cursor)
        switch key {
        case "left": cursor = max(0, cursor - 1)
        case "right": cursor = min(text.count, cursor + 1)
        case "up": cursor = 0
        case "down": cursor = text.count
        case "delete" where cursor > 0:
            text.remove(at: text.index(before: index))
            cursor -= 1
        case "space", "newline":
            guard text.utf8.count < 8192 else { return }
            text.insert(key == "space" ? " " : "\n", at: index)
            cursor += 1
        default: break
        }
    }

    mutating func takeDraft() -> String? {
        guard reviewing, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        defer { cancel() }
        return text
    }
}
