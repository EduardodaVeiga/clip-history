import AppKit
import ApplicationServices

/// Finds where the user is typing. Reads only positions, never text, and uses the same Accessibility permission as pasting.
@MainActor enum TextCursor {
    /// The text cursor if the app in front reports it, else a small text field, else the mouse, else the middle of the screen.
    static func locate() -> CGRect {
        if let (rect, source) = focused() {
            log.notice("position from \(source, privacy: .public)")
            return rect
        }
        let area = NSScreen.main?.visibleFrame ?? .zero
        let mouse = NSEvent.mouseLocation
        log.notice("position from \(area.contains(mouse) ? "mouse" : "screen middle", privacy: .public)")
        return CGRect(origin: area.contains(mouse) ? mouse : CGPoint(x: area.midX - PickerPanel.width / 2 + 28, y: area.minY + area.height * 0.75), size: .zero)
    }

    private static func focused() -> (CGRect, String)? {
        guard AXIsProcessTrusted() else { return nil }
        let system = AXUIElementCreateSystemWide()
        // An app that is busy must not hold up the picker.
        AXUIElementSetMessagingTimeout(system, 0.15)
        guard let value = copy(system, kAXFocusedUIElementAttribute), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = value as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.15)
        if let range = copy(element, kAXSelectedTextRangeAttribute),
           let rect = bounds(element, kAXBoundsForRangeParameterizedAttribute, range) { return (rect, "text cursor") }
        // Web pages in Safari and some other apps use markers instead of character ranges.
        if let range = copy(element, "AXSelectedTextMarkerRange"),
           let rect = bounds(element, "AXBoundsForTextMarkerRange", range) { return (rect, "text cursor") }
        var origin = CGPoint.zero, size = CGSize.zero
        if let p = copy(element, kAXPositionAttribute), let s = copy(element, kAXSizeAttribute),
           CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID(),
           AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size),
           size.height < 120, let rect = usable(CGRect(origin: origin, size: size)) { return (rect, "text field") }
        return nil
    }

    private static func copy(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func bounds(_ element: AXUIElement, _ name: String, _ range: CFTypeRef) -> CGRect? {
        var value: CFTypeRef?
        var rect = CGRect.zero
        guard AXUIElementCopyParameterizedAttributeValue(element, name as CFString, range, &value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetValue(value as! AXValue, .cgRect, &rect) else { return nil }
        return usable(rect)
    }

    /// Converts from top-left to bottom-left coordinates, and drops the empty or off-screen answers some apps give.
    private static func usable(_ rect: CGRect) -> CGRect? {
        guard rect.height > 0, rect.height < 400, let primary = NSScreen.screens.first else { return nil }
        let flipped = CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        return NSScreen.screens.contains { $0.frame.intersects(flipped.insetBy(dx: -1, dy: 0)) } ? flipped : nil
    }
}
