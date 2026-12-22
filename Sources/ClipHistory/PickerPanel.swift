import AppKit
import SwiftUI

enum PickerCommand { case move(Int), cycleKind(Int), paste(plain: Bool), copy, pin, delete, close }

/// Floats over the current app without activating, so that app stays ready to receive the paste.
final class PickerPanel: NSPanel {
    static let size = NSSize(width: 820, height: 520)
    var onCommand: ((PickerCommand) -> Void)?
    var closesOnFocusLoss = true

    init(rootView: some View) {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        title = "Clip History"
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { true }

    func show() {
        // `main` is the screen with keyboard focus, which is where the user is typing (the mouse may be elsewhere).
        if let area = NSScreen.main?.visibleFrame {
            setFrameOrigin(NSPoint(x: area.midX - Self.size.width / 2,
                                   y: max(area.minY, area.midY - Self.size.height / 2 + area.height * 0.06)))
        }
        makeKeyAndOrderFront(nil)
    }

    override func resignKey() {
        super.resignKey()
        if closesOnFocusLoss { onCommand?(.close) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handle(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && handle(event) { return }
        super.sendEvent(event)
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        // Let an accent or input-method composition finish first.
        if let editor = firstResponder as? NSTextView, editor.hasMarkedText() { return false }
        guard let command = command(for: event) else { return false }
        onCommand?(command)
        return true
    }

    private func command(for event: NSEvent) -> PickerCommand? {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch (event.keyCode, flags) {
        case (126, []): return .move(-1)
        case (125, []): return .move(1)
        case (116, []): return .move(-8)
        case (121, []): return .move(8)
        case (36, []), (76, []): return .paste(plain: false)
        case (36, .shift), (76, .shift): return .paste(plain: true)
        case (36, .command), (76, .command): return .copy
        case (53, _): return .close
        case (48, []): return .cycleKind(1)
        case (48, .shift): return .cycleKind(-1)
        case (51, .command): return .delete
        default: return flags == .command && event.charactersIgnoringModifiers?.lowercased() == "p" ? .pin : nil
        }
    }
}
