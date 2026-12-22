import AppKit
import ClipCore
import SwiftUI

enum PickerCommand { case move(Int), cycleKind(Int), paste(plain: Bool), copy, pin, delete, close }

/// Floats over the current app without activating, so that app stays ready to receive the paste.
final class PickerPanel: NSPanel {
    /// Room around the lens for its shadow. Clicks on fully clear areas go through to the app below.
    static let margin: CGFloat = 40
    static let width: CGFloat = 520
    static let size = NSSize(width: width + margin * 2, height: 680)
    private weak var model: PickerModel?
    private var scrolled: CGFloat = 0
    var onCommand: ((PickerCommand) -> Void)?
    var closesOnFocusLoss = true

    init(rootView: some View) {
        super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
        title = "Clip History"
        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        contentView = host
        host.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    override var canBecomeKey: Bool { true }

    override func mouseMoved(with event: NSEvent) { model?.hover(at: fromTop(event.locationInWindow)) }

    private func fromTop(_ point: NSPoint) -> CGPoint { CGPoint(x: point.x, y: frame.height - point.y) }

    /// Call after anything but the mouse changes the selection.
    func restMouse() { model?.rest(mouse: fromTop(mouseLocationOutsideOfEventStream)) }

    func show(model: PickerModel) {
        self.model = model
        let cursor = TextCursor.locate()
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: cursor.midX, y: cursor.midY)) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            let place = LensLayout.place(cursor: cursor, screen: area, width: Self.width, wanted: PickerView.height)
            model.opensAbove = place.above
            model.panelHeight = area.height
            model.columnEdge = area.maxY - place.edge
            setFrame(NSRect(x: place.x - Self.margin, y: area.minY, width: Self.size.width, height: area.height), display: true)
        }
        restMouse()
        makeKeyAndOrderFront(nil)
    }

    /// The clear margin may hang off the screen, so macOS must not push the window back.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func resignKey() {
        super.resignKey()
        if closesOnFocusLoss { onCommand?(.close) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handle(event) || super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown && handle(event) { return }
        if event.type == .scrollWheel {
            if event.phase == .began { scrolled = 0 }
            scrolled += event.scrollingDeltaY
            let step: CGFloat = event.hasPreciseScrollingDeltas ? 22 : 1
            let lines = Int(scrolled / step)
            if lines != 0 { scrolled -= CGFloat(lines) * step; onCommand?(.move(-lines)) }
            return
        }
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
