import Foundation

struct Corrections {
    struct Rule: Identifiable {
        let id = UUID()
        var source: String
        var replacement: String
        var context: String

        init(_ source: String, _ replacement: String, context: String = "") {
            self.source = source
            self.replacement = replacement
            self.context = context
        }
    }

    private(set) var enabled = false
    private(set) var rules: [Rule] = []
    private var replacements: [String: Rule] = [:]
    private var matcher: NSRegularExpression?

    private init() {}

    init(enabled: Bool, rules: [Rule]) throws {
        for (index, rule) in rules.enumerated() {
            let source = rule.source.trimmingCharacters(in: .whitespaces)
            let replacement = rule.replacement.trimmingCharacters(in: .whitespaces)
            let context = rule.context.trimmingCharacters(in: .whitespaces)
            if source.isEmpty && replacement.isEmpty && context.isEmpty { continue }
            let row = "第 \(index + 1) 条"
            guard !source.isEmpty, !replacement.isEmpty else { throw VoiceError("\(row)需要填写两种写法", "Row \(index + 1) needs both spellings.") }
            guard Draft.clean(source) == source, Draft.clean(replacement) == replacement else {
                throw VoiceError("\(row)不能包含换行或控制字符", "Row \(index + 1) contains a line break or control character.")
            }
            let key = Self.key(source)
            guard replacements[key] == nil else { throw VoiceError("\(row)的听错写法重复了", "Row \(index + 1) repeats a misheard spelling.") }
            guard context.isEmpty || (Draft.clean(context) == context &&
                context.components(separatedBy: CharacterSet(charactersIn: ",，、")).contains(where: {
                    let cue = $0.trimmingCharacters(in: .whitespaces)
                    return !cue.isEmpty && !cue.hasPrefix("!")
                })) else { throw VoiceError("\(row)需要至少一个有效的语境词", "Row \(index + 1) needs at least one positive context word.") }
            let entry = Rule(source, replacement, context: context)
            replacements[key] = entry
            self.rules.append(entry)
        }
        self.enabled = enabled
        if !replacements.isEmpty {
            let patterns = replacements.keys.sorted { $0.count > $1.count }.map(Self.pattern)
            matcher = try NSRegularExpression(pattern: patterns.joined(separator: "|"), options: .caseInsensitive)
        }
    }

    private static func key(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .folding(options: .caseInsensitive, locale: nil)
    }

    func containsSource(_ source: String) -> Bool {
        replacements[Self.key(source)] != nil
    }

    static func matches(_ query: String, source: String, replacement: String) -> Bool {
        let search = key(query)
        return search.isEmpty || key(source).contains(search) || key(replacement).contains(search)
    }

    static func pattern(_ key: String) -> String {
        // Keep names inside longer words intact, including accented and non-Latin letters.
        // Chinese text can still touch either side.
        func identifier(_ c: Character) -> Bool {
            (c.isLetter || c.isNumber || c == "_") && c.unicodeScalars.first?.properties.isIdeographic == false
        }
        let letter = #"[\p{L}\p{M}\p{N}_&&[^\p{Ideographic}]]"#
        let start = key.first.map(identifier) == true ? "(?<!\(letter))" : ""
        let end = key.last.map(identifier) == true ? "(?!\(letter))" : ""
        let words = key.components(separatedBy: " ").map(NSRegularExpression.escapedPattern(for:))
        return start + words.joined(separator: #"\s+"#) + end
    }

    func draft(_ raw: String) -> String? {
        guard let line = Draft.clean(raw) else { return nil }
        guard enabled, let matcher else { return line }
        // Scan only the original line. Replacement text is literal and never matched again.
        var output = ""
        var cursor = line.startIndex
        for match in matcher.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
            guard let range = Range(match.range, in: line),
                  let rule = replacements[Self.key(String(line[range]))] else { continue }
            if !rule.context.isEmpty {
                // Never turn a scoped Pro rule into a global replacement.
                continue
            }
            output += line[cursor..<range.lowerBound]
            output += rule.replacement
            cursor = range.upperBound
        }
        output += line[cursor...]
        return output
    }

    // Format only the visible draft. Rule matching needs the original spelling.
    func formattedDraft(_ raw: String) -> String? {
        guard let line = draft(raw) else { return nil }
        return Self.spaced(line)
    }

    static func spaced(_ line: String) -> String {
        var output = ""
        var cursor = line.startIndex
        let token = #/[A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)*(?:\+\+|#)?/#
        let han = #/\p{Script=Han}/# // Exclude punctuation shared with Han, such as "。".
        for word in line.matches(of: token) {
            // Keep ordinary quantities intact, but treat 0.4.3 as a version.
            guard word.output.contains(where: \.isLetter) ||
                  word.output.wholeMatch(of: #/[0-9]+(?:\.[0-9]+){2,}/#) != nil else { continue }
            let before = line[cursor..<word.range.lowerBound]
            output += before
            if before.suffix(1).wholeMatch(of: han) != nil { output += " " }
            output += word.output
            cursor = word.range.upperBound
            if line[cursor...].prefix(1).wholeMatch(of: han) != nil { output += " " }
        }
        output += line[cursor...]
        return output
    }

    var storedValue: [String: Any] {
        ["enabled": enabled, "rules": rules.map { ["source": $0.source, "replacement": $0.replacement, "context": $0.context] }]
    }

    static func saved(_ value: [String: Any]?) -> Corrections {
        guard let enabled = value?["enabled"] as? Bool,
              let entries = value?["rules"] as? [[String: String]] else { return Corrections() }
        let rules = entries.map { Rule($0["source"] ?? "", $0["replacement"] ?? "", context: $0["context"] ?? "") }
        return (try? Corrections(enabled: enabled, rules: rules)) ?? Corrections()
    }
}
