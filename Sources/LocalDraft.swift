import Foundation

extension Draft {
    // Apply only to displayed local drafts. Keep original transcripts available in History.
    static func local(_ raw: String, correctTerms: Bool = true) -> String? {
        guard let line = clean(raw) else { return nil }
        // Leave commands, paths, snippets and quoted spellings alone.
        guard line.range(of: #"'[^']+'"#, options: .regularExpression) == nil,
              !line.contains(where: { "/\\`$|<>=_@\"“”‘’".contains($0) }),
              line.range(of: #"^(?:git|npm|pnpm|yarn|docker|kubectl|swift|python3?|curl|ssh|brew|make)\s"#,
                         options: [.regularExpression, .caseInsensitive]) == nil else { return spaced(line) }

        var text = line
        if correctTerms, line.range(of: #"我说的是|(?:^|[，,。！？\s])不是|\bi meant\b"#,
                                    options: [.regularExpression, .caseInsensitive]) == nil {
            text = LocalTerms.repair(text)
            for (pattern, replacement) in localSpellings {
                text = text.replacingOccurrences(of: pattern, with: replacement,
                                                options: [.regularExpression, .caseInsensitive])
            }
        }
        text = spaced(text)
        // Apple can supply clause breaks without a final stop. Avoid adding one to
        // fragments, version numbers, filenames, or already punctuated sentences.
        if text.contains("，"), text.last?.isIdeogram == true,
           text.filter({ $0.isIdeogram }).count >= 10 {
            text += "。"
        } else if text.contains(", "), text.split(separator: " ").count >= 6,
                  let last = text.split(separator: " ").last,
                  last.allSatisfy({ $0.isASCII && $0.isLetter }) {
            text += "."
        }
        return text
    }

    // Never rewrite ambiguous sounds in isolation. Require the neighboring words
    // to identify the tool, and leave ambiguous names such as "Git 仓库" intact.
    private static let localSpellings = [
        (#"(?<![A-Za-z0-9])PostgreSQL(\s*(?:的\s*)?)连接尺(?=有没有|是否|配置|大小|泄漏|[，。？！,?!]|$)"#, "PostgreSQL$1连接池"),
        (#"((?:iTerm2|终端|Codex|Claude Code)\s*(?:里|中)?\s*切换(?:到)?\s*(?:上一个|下一个)?\s*)station(?![A-Za-z0-9])"#, "$1Session"),
        (#"((?:切换(?:到)?|上一个|下一个|这个)\s*)session(?![A-Za-z0-9])"#, "$1Session"),
        (#"(?<![A-Za-z0-9])session(?=\s*(?:切换|列表|分屏|会话))"#, "Session"),
        (#"((?:Session\s*切换|会话切换|分屏切换|项目词库|语音识别|按键设置)(?:功能)?\s*(?:也)?(?:放到|加到|加入|放进)\s*)贝壳(?=版|里|中|[，。？！,?!]|$)"#, "$1Basic"),
        (#"(检查|打开|查看|访问|克隆|更新|同步|推送到|提交到|来自)\s*给他(?=\s*(?:的\s*)?(?:仓库|代码库|拉取请求))"#, "$1GitHub"),
        (#"(?<![很最更众许诸])多可(?=\s*(?:配置|镜像|容器|网络|Compose\b))"#, "Docker"),
        (#"(?<![A-Za-z])poster\s+sql(?=\s*(?:连接池|数据库|查询|为什么连不上|无法连接|database\b|connection\b))"#, "PostgreSQL"),
        (#"\bdoctor(?=\s+(?:compose|container|image|configuration)\b)"#, "Docker"),
        (#"\b(review|merge|open|approve)\s+((?:(?:a|the|this|that|my)\s+)?)pool(?=\s+requests?\b)"#, "$1 $2pull")
    ]
}

private extension Character {
    var isIdeogram: Bool { unicodeScalars.first?.properties.isIdeographic == true }
}
