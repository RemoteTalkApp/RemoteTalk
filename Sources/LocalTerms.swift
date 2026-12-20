import Foundation

// The speech model can use the full vocabulary. Written substitutions need a
// narrower set of candidates and a matching cue beside the suspect word.
enum LocalTerms {
    private struct Cue {
        let pattern: NSRegularExpression
        let names: [String]

        init(_ pattern: String, _ names: String...) {
            self.pattern = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            self.names = names
        }
    }

    // Only capture the name. Preserve the surrounding words and punctuation.
    private static let cues = [
        Cue(#"(?:检查|打开|查看|访问|克隆|更新|同步|推送到|提交到|来自|clone |open |check )\s*(给\s*tab|[gj][a-z]{1,9}(?:\s+(?:up|hub|hop|lab|lap|tab))?)\s*(?=(?:的\s*)?(?:仓库|代码库|拉取请求|repository\b|repo\b))"#, "GitHub", "GitLab"),
        Cue(#"(?:在|推送到|提交到)\s*([gj][a-z]{3,8})\s*(?=里面|上|创建|新建|提交|查找)"#, "GitHub", "GitLab"),
        Cue(#"(?<![a-z0-9_.-])(d[a-z]{2,9}|do\s*[可克]|多[克客课科])\s*(?=配置|镜像|容器|网络|compose\b|container\b|image\b|configuration\b)"#, "Docker"),
        Cue(#"(?<![a-z0-9_.-])(post[a-z]{2,13}(?:\s+sql)?)\s*(?=(?:的\s*)?(?:连接[池尺]|数据库|查询|为什么连不上|无法连接|database\b|connection\b))"#, "PostgreSQL"),
        Cue(#"(?<![a-z0-9_.-])(s[a-z]{3,10}|[塞赛][省申声生神])\s*(?=切换|列表|分屏|会话|switching\b)"#, "Session"),
        Cue(#"(?:切换到|上一个|下一个|switch to the next )\s*(s[a-z]{3,10}|[塞赛][省申声生神])(?![a-z0-9_.-])"#, "Session"),
        Cue(#"(?:用|让|请|ask |use )\s*(c[a-z]{2,11}(?:\s+code)?)\s*(?=(?:的|来|帮我|to )?\s*(?:检查|审查|审核|修复|提交|review\b|check\b|fix\b))"#, "Claude Code", "Codex"),
        Cue(#"(?:交给|codex\s*还是)\s*(c[a-z]{3,11}(?:\s+code)?)(?![a-z0-9_.-])"#, "Claude Code"),
        Cue(#"(?<![a-z0-9_.-])(cod[a-z]{2,5})\s*(?=(?:刚才|刚刚|之前)?(?:提交|生成|修改|写)的?(?:代码|补丁|改动))"#, "Codex"),
        Cue(#"(?<![a-z0-9_.-])(api\s*k[a-z]{0,3})\s*(?=(?:是否|有没有|已经)?过期|失效|泄露|(?:before it )?expires?\b)"#, "API Key"),
        Cue(#"(?:重启|启动|清空|restart |start )\s*(r[a-z]{3,7})\s*(?=服务|缓存|集群|service\b|cache\b|cluster\b)"#, "Redis"),
        Cue(#"(?:切换|词库|识别|按键)(?:功能)?\s*(?:也)?(?:放到|加入|加到|放进)\s*(b[a-z]{3,7})\s*(?=和\s*(?:pro|por|paul)\s*(?:版|里|中))"#, "Basic"),
        Cue(#"(?:切换|词库|识别|按键)(?:功能)?\s*(?:也)?(?:放到|加入|加到|放进)\s*basic\s*和\s*(pro|por|paul)\s*(?=版|里|中)"#, "Pro")
    ]

    // English respellings and tone-free Mandarin syllables from local ASR.
    // An alias is only considered inside one of its name's contexts above.
    private static let sounds: [String: String] = [
        "geitab": "GitHub",
        "duoke": "Docker", "doke": "Docker",
        "postgressircle": "PostgreSQL", "postgresequel": "PostgreSQL",
        "saisheng": "Session", "saishen": "Session", "seshon": "Session",
        "clackcode": "Claude Code",
        "apik": "API Key", "retit": "Redis", "paul": "Pro", "por": "Pro"
    ]

    // Keep the sounds of both syllables. Dropping all vowels would, for
    // example, confuse unrelated project names with GitHub or GitLab.
    private static func pronunciation(_ heard: String) -> String? {
        if heard.wholeMatch(of: #/[gj][aei][td]h?[ou][bp]/#) != nil { return "GitHub" }
        if heard.wholeMatch(of: #/g[ei][td]la[bp]/#) != nil { return "GitLab" }
        if heard.wholeMatch(of: #/cl(?:o|au)[cdt]?co[dt]e?/#) != nil { return "Claude Code" }
        return sounds[heard]
    }

    private static func key(_ word: String) -> String {
        let latin = word.utf8.allSatisfy { $0 < 128 } ? word : word.applyingTransform(.toLatin, reverse: false) ?? word
        return latin.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .filter { !$0.isWhitespace }
    }

    private static let vocabulary = Set((DeveloperVocabulary.english + OnDevice.developerTerms).map(key))

    private static func resolve(_ word: String, among names: [String]) -> String? {
        let heard = key(word)
        if let exact = names.first(where: { key($0) == heard }) { return exact }
        guard !vocabulary.contains(heard) else { return nil }
        if let name = pronunciation(heard), names.contains(name) { return name }
        // Keep legitimate English words and neighboring product names intact.
        guard !["code", "coder", "codec", "codes", "reddit", "cloudcode", "clockcode"].contains(heard) else { return nil }
        let close = names.filter { name in
            let target = key(name)
            guard target.count >= 5, heard.prefix(2) == target.prefix(2),
                  !heard.hasPrefix(target), !target.hasPrefix(heard) else { return false }
            return oneTypo(heard, target)
        }
        return close.count == 1 ? close[0] : nil
    }

    // One insertion, deletion, substitution or adjacent transposition.
    private static func oneTypo(_ a: String, _ b: String) -> Bool {
        if a.count != b.count { return a.difference(from: b).count == 1 }
        let mismatch = zip(a, b).drop(while: { $0 == $1 })
        let rest = Array(mismatch)
        guard rest.count > 1, rest[1].0 != rest[1].1 else {
            return rest.dropFirst().allSatisfy { $0 == $1 }
        }
        return rest[0].0 == rest[1].1 && rest[0].1 == rest[1].0 &&
            rest.dropFirst(2).allSatisfy { $0 == $1 }
    }

    static func repair(_ line: String) -> String {
        var text = line
        for cue in cues {
            let matches = cue.pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            for match in matches.reversed() {
                // A cue like "image" can be part of DokerImage. Never split identifiers.
                guard let range = Range(match.range(at: 1), in: text),
                      text[range.upperBound...].first?.isIdentifierPart != true,
                      let name = resolve(String(text[range]), among: cue.names) else { continue }
                text.replaceSubrange(range, with: name)
            }
        }
        return text
    }
}

private extension Character {
    var isIdentifierPart: Bool { isASCII && (isLetter || isNumber || self == "_" || self == "-") }
}
