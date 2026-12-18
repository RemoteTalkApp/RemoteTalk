import AppKit

if CommandLine.arguments.contains("--check-key") {
    do {
        _ = try PlanKey.load(AISettings.load())
        print("ASR credential available")
    } catch {
        print("No compatible ASR credential")
        exit(1)
    }
    exit(0)
}
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
