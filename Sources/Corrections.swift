import Foundation

extension Draft {
    static func formatted(_ raw: String) -> String? {
        clean(raw).map(spaced)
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
}
