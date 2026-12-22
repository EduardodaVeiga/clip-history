import AppKit
import ClipCore

MainActor.assumeIsolated {
    #if DEBUG
    if CommandLine.arguments.contains("--demo") { try! Demo.run(dark: CommandLine.arguments.contains("--dark")) }
    #endif
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    do {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let controller = AppController(store: try Store(directory: support.appendingPathComponent("Clip History")))
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    } catch {
        let alert = NSAlert()
        alert.messageText = "Clip History couldn't open its history file"
        alert.informativeText = "\(error)"
        alert.runModal()
    }
}
