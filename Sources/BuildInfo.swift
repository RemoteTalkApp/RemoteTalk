import Foundation

struct BuildInfo {
    static let edition = "RemoteTalk Basic"

    static let current = BuildInfo(Bundle.main.infoDictionary ?? [:])
    let title: String
    let revision: String

    init(_ info: [String: Any]) {
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        title = "\(Self.edition) \(version) (\(build))"
        revision = info["RemoteTalkRevision"] as? String ?? "unknown"
    }

    var description: String { "\(title) · Git \(revision)" }
}
