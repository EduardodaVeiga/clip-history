#if DEBUG
import AppKit
import Carbon.HIToolbox
import ClipCore
import SwiftUI

/// `ClipHistory --demo`: sample data, a private pasteboard and a temporary folder. Never touches the real clipboard or history.
/// Presses keys in the picker, prints what happened, and can save pictures instead (--shot path).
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
        let files = RawCapture(items: [[Rep(type: "public.file-url", data: Data("file:///System/Applications/Calculator.app".utf8))]],
                               appName: "Finder", appBundleID: "com.apple.finder")
        try store.insert(Classifier.classify(files)!, at: .now - 6600)
        _ = try add("git log --oneline --graph", "Terminal", "com.apple.Terminal", minutes: 85)
        let picture = ImageRenderer(content: DemoHills().frame(width: 1200, height: 675))
        picture.scale = 2
        let image = RawCapture(items: [[Rep(type: "public.tiff", data: picture.nsImage!.tiffRepresentation!)]], appName: "Photos", appBundleID: "com.apple.Photos")
        try store.setOCR(try store.insert(Classifier.classify(image)!, at: .now - 2900), "")
        _ = try add("Meet at the north entrance, by the bike racks. If the gate is closed, ring the second bell and ask for Marta. She has the spare key.", "Notes", "com.apple.Notes", minutes: 26)
        _ = try add("https://developer.apple.com/design/human-interface-guidelines", "Safari", "com.apple.Safari", minutes: 11)
        _ = try add("#2E7A5C", "Preview", "com.apple.Preview", minutes: 4)
        _ = try add("hello, can we move Thursday to 3pm?", "Mail", "com.apple.mail", minutes: 1)

        if let i = CommandLine.arguments.firstIndex(of: "--shot") { try shots(store, dark: dark, CommandLine.arguments[i + 1], dir) }
        let controller = AppController(store: store, pasteboard: pb)
        if CommandLine.arguments.contains("--hotkey") { hotKeyCheck(dir) }
        if CommandLine.arguments.contains("--hover") { hoverCheck(controller, dir) }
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
                key(125); key(125); key(35, .command, "p"); say("cmd-P on color")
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

    /// Sweeps a pretend mouse down the column and back up, one small step at a time. The lens must follow without skipping
    /// entries, must stay under the pointer, and must not move while the pointer is still.
    static func hoverCheck(_ controller: AppController, _ dir: URL) -> Never {
        controller.panel.closesOnFocusLoss = false
        let model = controller.model, panel = controller.panel!
        var problems = 0
        func pause(_ seconds: Double = 0.03) { RunLoop.main.run(until: .now + seconds) }
        func mouse(_ y: CGFloat) {
            panel.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: panel.frame.width / 2, y: panel.frame.height - y), modifierFlags: [],
                                                      timestamp: 0, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
            pause()
        }
        func expect(_ ok: Bool, _ what: String) { if !ok { problems += 1; print("PROBLEM:", what) } }
        DispatchQueue.main.async {
            controller.open()
            pause(0.5)
            let start = model.selectedIndex, opened = model.columnFrame
            var y = opened.minY + 20, visited = [start]
            for (name, step) in [("down", 3.0), ("up", -3.0)] {
                for _ in 0..<400 {
                    let before = model.selectedIndex
                    y += step
                    guard y > model.columnFrame.minY + 4, y < model.columnFrame.maxY - 4 else { break }
                    mouse(y)
                    let now = model.selectedIndex
                    if now != before {
                        visited.append(now)
                        // The first pick can be anywhere; after that, neighbours only.
                        expect(visited.count <= 2 || now == before + (step > 0 ? 1 : -1), "\(name): jumped from \(before) to \(now)")
                        expect(!model.neighbours.contains { $0.id != model.selectedID && model.lineFrames[$0.id]?.contains(CGPoint(x: 300, y: y)) == true }, "\(name): pointer is not over lens \(now)")
                        expect(abs(model.columnFrame.minY - opened.minY) < 0.5 && abs(model.columnFrame.height - opened.height) < 0.5, "\(name): the window moved or changed size at \(now)")
                        for _ in 0..<3 { mouse(y) }
                        expect(model.selectedIndex == now, "\(name): moved while the mouse was still")
                    }
                }
                print(name, "visited", visited)
            }
            expect(Set(visited).count >= 8, "did not reach every line")
            let column = model.columnFrame, index = model.selectedIndex
            controller.perform(.move(1)); pause(0.3)
            expect(model.selectedIndex == index + 1, "arrow key after hovering")
            expect(model.columnFrame == column, "column jumped when the keyboard took over")
            for _ in 0..<12 { controller.perform(.move(1)); pause(); expect(model.columnFrame == opened, "size changed on arrow keys") }
            for kind in ClipKind.allCases { model.kind = kind; pause(); expect(model.columnFrame == opened, "size changed filtering \(kind)") }
            model.kind = nil
            for query in ["older 1", "git", "zzz"] { model.query = query; pause(); expect(model.columnFrame == opened, "size changed searching \(query)") }
            expect(abs(opened.height - PickerView.height) < 0.5, "height is \(opened.height), planned \(PickerView.height)")
            print("height", opened.height)
            print(problems == 0 ? "hover ok" : "\(problems) problems")
            try? FileManager.default.removeItem(at: dir)
            fflush(stdout)
            exit(problems == 0 ? 0 : 1)
        }
        NSApplication.shared.run()
        exit(1)
    }

    /// Opens the picker with its real focus behaviour (closes when it loses focus) and reports whether it stays open.
    static func focusCheck(_ controller: AppController, _ dir: URL) -> Never {
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: controller.panel, queue: nil) { _ in
                // Tells a real click or key press by the person at the Mac apart from a bug.
                func ago(_ type: CGEventType) -> String { String(format: "%.2fs", CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: type)) }
                print(name.rawValue, String(format: "at %.2f", ProcessInfo.processInfo.systemUptime), "| last click", ago(.leftMouseDown), "ago, key", ago(.keyDown), "ago, front:", NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")
            }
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

    /// Saves pictures of the picker over a made-up document, one per kind of entry. Photographs only this app's own windows.
    static func shots(_ store: Store, dark: Bool, _ path: String, _ dir: URL) throws -> Never {
        typealias Shoot = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        let shoot = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")!, to: Shoot.self)
        let cases: [(String, Int, String)] = [("text", 4, ""), ("image", 5, ""), ("color", 2, ""), ("link", 3, ""), ("file", 7, ""), ("search", 0, "older 1"), ("empty", 0, "zzz")]
        // The sharpest screen gives the best pictures.
        let area = NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }!.visibleFrame
        let windows = cases.map { name, index, query in
            let model = PickerModel(store: store)
            model.canPaste = true
            model.prepareToOpen()
            model.query = query
            if query.isEmpty { model.selectedID = model.visible[index].id }
            let window = NSWindow(contentRect: NSRect(x: area.minX, y: area.minY, width: 1100, height: 760), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: DemoDesk(dark: dark, model: model))
            window.orderFrontRegardless()
            return (name, window)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            for (name, window) in windows {
                guard let image = shoot(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue() else { print("no picture of", name); continue }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(path)-\(name).png"))
            }
            try? FileManager.default.removeItem(at: dir)
            exit(0)
        }
        NSApplication.shared.run()
        exit(1)
    }
}

private struct DemoDesk: View {
    let dark: Bool
    let model: PickerModel
    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: dark ? [Color(red: 0.07, green: 0.16, blue: 0.28), Color(red: 0.36, green: 0.22, blue: 0.28)]
                                        : [Color(red: 0.42, green: 0.64, blue: 0.88), Color(red: 0.90, green: 0.68, blue: 0.58)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 14) {
                Text("Saturday plan").font(.system(size: 26, weight: .bold))
                Text("Hi all, a few notes before the weekend. The workshop starts at nine, and lunch is on us.\nBring something warm, since the back room has no heating.").lineSpacing(5)
                HStack(spacing: 1) { Text("Where to go: "); Rectangle().fill(.blue).frame(width: 2, height: 20) }
                Spacer()
            }
            .font(.system(size: 16)).padding(28).frame(width: 800, height: 640, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 16)).shadow(color: .black.opacity(0.25), radius: 26, y: 12)
            .offset(x: 70, y: 60)
            PickerView(model: model) { _ in }.offset(x: 145, y: 215)
        }
        .frame(width: 1100, height: 760, alignment: .topLeading).clipped()
    }
}

private struct DemoHills: View {
    var body: some View {
        Canvas { c, s in
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(colors: [Color(red: 0.98, green: 0.78, blue: 0.55), Color(red: 0.93, green: 0.52, blue: 0.47)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
            c.fill(Path(ellipseIn: CGRect(x: s.width * 0.62, y: s.height * 0.2, width: s.height * 0.26, height: s.height * 0.26)), with: .color(.white.opacity(0.9)))
            for (i, color) in [Color(red: 0.55, green: 0.36, blue: 0.50), Color(red: 0.30, green: 0.28, blue: 0.45), Color(red: 0.13, green: 0.18, blue: 0.32)].enumerated() {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: s.height))
                for x in stride(from: 0, through: s.width, by: 4) {
                    let angle = x / s.width * .pi * 2 * (1.1 + 0.5 * CGFloat(i)) + CGFloat(i) * 2
                    p.addLine(to: CGPoint(x: x, y: s.height * (0.58 + 0.13 * CGFloat(i)) + sin(angle) * s.height * 0.07))
                }
                p.addLine(to: CGPoint(x: s.width, y: s.height))
                p.closeSubpath()
                c.fill(p, with: .color(color))
            }
        }
    }
}
#endif
