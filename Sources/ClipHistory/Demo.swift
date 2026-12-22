#if DEBUG
import AppKit
import Carbon.HIToolbox
import ClipCore

/// `ClipHistory --demo`: sample data, a private pasteboard and a temporary folder. Never touches the real clipboard or history.
/// Presses keys in the picker, prints what happened, and can save a picture of its own window (--shot path).
@MainActor enum Demo {
    static func run(dark: Bool) throws -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-demo-\(UUID())")
        let store = try Store(directory: dir)
        let pb = NSPasteboard(name: .init("clip-demo-\(UUID())"))
        func add(_ s: String, _ app: String, _ id: String, minutes: Double) throws -> Int64 {
            let raw = RawCapture(items: [[Rep(type: "public.utf8-plain-text", data: Data(s.utf8))]], appName: app, appBundleID: id)
            return try store.insert(Classifier.classify(raw)!, at: .now - minutes * 60)
        }
        let pin = try add("Sample address\n100 Example Street, Springfield", "Notes", "com.apple.Notes", minutes: 3000)
        try store.setPinned(pin, true)
        for i in 0..<30 { _ = try add("Older note number \(i)", "TextEdit", "com.apple.TextEdit", minutes: 200 + Double(i) * 45) }
        _ = try add("#FF6A00", "Preview", "com.apple.Preview", minutes: 40)
        _ = try add("https://developer.apple.com/design/human-interface-guidelines", "Safari", "com.apple.Safari", minutes: 22)
        let files = RawCapture(items: [[Rep(type: "public.file-url", data: Data("file:///System/Applications/Calculator.app".utf8))]],
                               appName: "Finder", appBundleID: "com.apple.finder")
        try store.insert(Classifier.classify(files)!, at: .now - 600)
        let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/Maps.app")
        icon.size = NSSize(width: 512, height: 512)
        let image = RawCapture(items: [[Rep(type: "public.tiff", data: icon.tiffRepresentation!)]], appName: "Safari", appBundleID: "com.apple.Safari")
        let imageID = try store.insert(Classifier.classify(image)!, at: .now - 120)
        try store.setOCR(imageID, "")
        _ = try add("func greet(_ name: String) {\n    print(\"Hello, \\(name)\")\n}", "Terminal", "com.apple.Terminal", minutes: 1)

        let controller = AppController(store: store, pasteboard: pb)
        if CommandLine.arguments.contains("--hotkey") { hotKeyCheck(dir) }
        if CommandLine.arguments.contains("--focus") { focusCheck(controller, dir) }
        controller.panel.closesOnFocusLoss = false
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], _ chars: String = "") {
            let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: controller.panel.windowNumber,
                                     context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
            if !flags.contains(.command) || !controller.panel.performKeyEquivalent(with: e) { controller.panel.sendEvent(e) }
        }
        func say(_ label: String) { print(label.padding(toLength: 18, withPad: " ", startingAt: 0), controller.model.selected?.title ?? "-", "| visible", controller.model.visible.count) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            controller.open(); say("open")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                key(125); say("down")
                key(126); key(126); say("up up (pin)")
                key(125); key(125); key(35, .command, "p"); say("cmd-P on image")
                key(35, .command, "p"); say("cmd-P again")
                key(48); say("tab (text)")
                key(48, .shift); say("shift-tab (all)")
                key(4, [], "h"); key(14, [], "e"); key(37, [], "l"); key(37, [], "l"); key(31, [], "o")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    say("typed hello")
                    print("search text:", controller.model.query)
                    key(36, .command)
                    print("cmd-enter copied:", pb.string(forType: .string)?.prefix(12) ?? "nil", "| closed:", !controller.panel.isVisible)
                    controller.open()
                    key(51, .command); say("cmd-delete")
                    let first = controller.model.selected?.kind
                    key(53); print("esc closed:", !controller.panel.isVisible)
                    controller.open(); print("reopened on kind:", first.map { "\($0)" } ?? "-")
                    // A copy made while the picker is open should be noticed and appear by itself.
                    controller.watcher.start()
                    pb.clearContents(); pb.setString("copied live", forType: .string)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                        let live = controller.model.visible.filter { $0.text == "copied live" }.count
                        print("live copy recorded:", live, "| total", controller.model.visible.count)
                        if let i = CommandLine.arguments.firstIndex(of: "--shot") { capture(controller.panel, CommandLine.arguments[i + 1]) }
                        try? FileManager.default.removeItem(at: dir)
                        fflush(stdout); exit(0)
                    }
                }
            }
        }
        app.run()
        exit(0)
    }

    /// Registers the shortcut code on an unused key (⌃⇧F19), then delivers it inside the app and as a real key press.
    static func hotKeyCheck(_ dir: URL) -> Never {
        var fired = 0
        let hotKey = HotKey(keyCode: kVK_F19, modifiers: controlKey | shiftKey) { fired += 1; print("fired") }
        print("registered", hotKey != nil, "| may post keys", CGPreflightPostEventAccess())
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            var event: EventRef?
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
            print("internal delivery status", SendEventToEventTarget(event, GetApplicationEventTarget()), "count", fired)
            if CGPreflightPostEventAccess() {
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_F19), keyDown: down)
                    e?.flags = [.maskControl, .maskShift]; e?.post(tap: .cghidEventTap)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                print("total fired", fired)
                try? FileManager.default.removeItem(at: dir)
                exit(0)
            }
        }
        withExtendedLifetime(hotKey) { NSApplication.shared.run() }
        exit(1)
    }

    /// Opens the picker with its real focus behaviour (closes when it loses focus) and reports whether it stays open.
    static func focusCheck(_ controller: AppController, _ dir: URL) -> Never {
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: controller.panel, queue: nil) { _ in print(name.rawValue) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if CommandLine.arguments.contains("--menu") {
                // Opens the menu bar menu for real, picks its first item, and lets the menu close.
                let item = controller.showMenuForDemo()
                let pick = Timer(timeInterval: 0.6, repeats: false) { _ in
                    print("menu open, picking:", item.menu?.item(at: 0)?.title ?? "-")
                    item.menu?.cancelTracking()
                    item.menu?.performActionForItem(at: 0)
                }
                RunLoop.main.add(pick, forMode: .common)
                item.button?.performClick(nil)
            } else { controller.toggle() }
            print("after open: visible", controller.panel.isVisible, "key", controller.panel.isKeyWindow)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                print("1.5s later: visible", controller.panel.isVisible, "key", controller.panel.isKeyWindow, "frame", controller.panel.frame)
                try? FileManager.default.removeItem(at: dir)
                exit(controller.panel.isVisible ? 0 : 1)
            }
        }
        NSApplication.shared.run()
        exit(1)
    }

    /// Photographs only this app's own window: once as composited on screen, once as plain view contents.
    static func capture(_ window: NSWindow, _ path: String) {
        typealias Shoot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let image = unsafeBitCast(symbol, to: Shoot.self)(.null, 8, UInt32(window.windowNumber), 0)?.takeRetainedValue() {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-window.png"))
        } else { print("no window image") }
        if let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "-view.png"))
        }
    }
}
#endif
