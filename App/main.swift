import AppKit

if CommandLine.arguments.dropFirst().first == "--version" {
    print(BuildInfo.current.description)
    exit(0)
}

// A hook left by a previous installation must never start Basic.
if CommandLine.arguments.dropFirst().first == "--learn-submission" { exit(0) }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
