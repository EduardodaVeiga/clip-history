import AppKit
import Carbon.HIToolbox
import ClipCore
import os
import ServiceManagement

/// Never logs clipboard contents. Read with: /usr/bin/log show --last 5m --predicate 'subsystem == "local.cliphistory"'
let log = Logger(subsystem: "local.cliphistory", category: "picker")

@MainActor final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let store: Store
    let pasteboard: NSPasteboard
    let model: PickerModel
    private(set) var panel: PickerPanel!
    private(set) var watcher: Watcher!
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var askedForPaste = false

    init(store: Store, pasteboard: NSPasteboard = .general) {
        self.store = store; self.pasteboard = pasteboard
        model = PickerModel(store: store)
        super.init()
        watcher = Watcher(store: store, pasteboard: pasteboard) { [weak self] in
            if self?.panel.isVisible == true { self?.model.reload() }
        }
        panel = PickerPanel(rootView: PickerView(model: model) { [weak self] in self?.perform($0) })
        panel.onCommand = { [weak self] in self?.perform($0) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? store.prune()
        watcher.start()
        installMenus()
        hotKey = HotKey(keyCode: kVK_ANSI_C, modifiers: cmdKey | shiftKey) { [weak self] in
            log.notice("shortcut received")
            self?.toggle()
        }
        log.notice("shortcut registered: \(self.hotKey != nil)")
        if hotKey == nil {
            alert("⌘⇧C is taken", "Another app is already using this shortcut. You can still open the history from the menu bar.")
        }
        if !UserDefaults.standard.bool(forKey: "didSetUpLogin") {
            UserDefaults.standard.set(true, forKey: "didSetUpLogin")
            do { try SMAppService.mainApp.register() } catch { NSLog("Clip History could not start at login: \(error)") }
        }
    }

    /// Opening the app again from Finder or Spotlight shows the picker.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        log.notice("opened from Finder or Spotlight")
        if !panel.isVisible { open() }
        return false
    }

    @objc func toggle() { panel.isVisible ? perform(.close) : open() }

    func open() {
        watcher.check()
        try? store.prune()
        model.canPaste = Paster.isAllowed
        model.prepareToOpen()
        panel.show(model: model)
        log.notice("picker opened: visible \(self.panel.isVisible), key \(self.panel.isKeyWindow), at \(NSStringFromRect(self.panel.frame), privacy: .public)")
    }

    func perform(_ command: PickerCommand) {
        switch command {
        case .move(let delta):
            model.move(delta)
            panel.restMouse()
        case .cycleKind(let delta): model.cycleKind(delta)
        case .close:
            if panel.isVisible { log.notice("picker closed") }
            panel.orderOut(nil)
        case .copy: putBack(plain: false, paste: false)
        case .paste(let plain): putBack(plain: plain, paste: true)
        case .pin:
            guard let item = model.selected else { return }
            try? store.setPinned(item.id, !item.pinned)
            model.reload()
        case .delete:
            guard let item = model.selected else { return }
            try? store.delete(item.id)
            model.reload()
        }
    }

    private func putBack(plain: Bool, paste: Bool) {
        guard let item = model.selected, let reps = try? store.reps(item.id), let text = try? store.fullText(item.id) else { return }
        PasteboardIO.write(kind: item.kind, text: text, reps: reps, plainText: plain, to: pasteboard)
        watcher.ignoreCurrentContents()
        try? store.touch(item.id)
        panel.orderOut(nil)
        guard paste else { return }
        if Paster.isAllowed {
            // Gives the app underneath a moment to take keyboard focus back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { Paster.pressPaste() }
        } else if !askedForPaste {
            askedForPaste = true
            Paster.requestPermission()
        }
    }

    // MARK: Menus

    private func installMenus() {
        // Never shown, but gives the search field its usual ⌘A, ⌘C, ⌘X, ⌘V and ⌘Z.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        main.addItem(NSMenuItem())
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main

        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "clipboard", accessibilityDescription: "Clip History")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
        statusItem = status
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            return item
        }
        add("Open Clip History", #selector(toggle), "c").keyEquivalentModifierMask = [.command, .shift]
        if pasteboard.accessBehavior == .alwaysDeny {
            _ = add("Allow Clipboard Access…", #selector(openPrivacySettings))
        }
        if !Paster.isAllowed { _ = add("Turn On Pasting…", #selector(turnOnPasting)) }
        let keys = NSMenu()
        for line in ["↑ ↓   Move", "↩   Paste", "⇧↩   Paste as plain text", "⌘↩   Copy only", "⇥   Change type", "⌘P   Pin or unpin", "⌘⌫   Delete", "esc   Close"] {
            keys.addItem(withTitle: line, action: nil, keyEquivalent: "")
        }
        menu.addItem(withTitle: "Keys", action: nil, keyEquivalent: "").submenu = keys
        menu.addItem(.separator())
        add("Start at Login", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        _ = add("Clear History…", #selector(clearHistory))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Clip History", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    #if DEBUG
    func showMenuForDemo() -> NSStatusItem { installMenus(); return statusItem! }
    #endif

    @objc private func turnOnPasting() { Paster.requestPermission() }
    @objc private func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!)
    }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { alert("Couldn't change this setting", error.localizedDescription) }
    }
    @objc private func clearHistory() {
        let alert = NSAlert()
        alert.messageText = "Clear clipboard history?"
        alert.informativeText = "This can't be undone."
        alert.addButton(withTitle: "Clear, Keep Pinned").hasDestructiveAction = true
        alert.addButton(withTitle: "Clear Everything").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        NSApp.activate()
        let answer = alert.runModal()
        guard answer != .alertThirdButtonReturn else { return }
        do { try store.clear(includingPinned: answer == .alertSecondButtonReturn) } catch { self.alert("Couldn't clear the history", "\(error)") }
    }

    private func alert(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate()
        alert.runModal()
    }
}
