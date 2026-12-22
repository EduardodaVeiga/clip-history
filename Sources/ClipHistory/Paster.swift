import AppKit
import ApplicationServices

enum Paster {
    static var isAllowed: Bool { AXIsProcessTrusted() }

    /// Shows the macOS prompt that leads to Privacy & Security > Accessibility.
    static func requestPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// Presses ⌘V in the app in front.
    static func pressPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        // Keeps a Shift still held from ⇧↩ from turning this into ⇧⌘V.
        source?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitSystemDefinedEvents],
                                                           state: .eventSuppressionStateSuppressionInterval)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cgSessionEventTap)
        }
    }
}
