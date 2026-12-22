import AppKit
import ClipCore

/// Notices new copies and files them away. macOS has no "clipboard changed" event, so this checks a counter.
@MainActor final class Watcher {
    private let store: Store
    private let pasteboard: NSPasteboard
    private let onChange: @MainActor () -> Void
    private var lastChange: Int
    private var timer: Timer?
    private let ingestQueue = DispatchQueue(label: "ingest", qos: .userInitiated)
    private let ocrQueue = DispatchQueue(label: "ocr", qos: .utility)

    init(store: Store, pasteboard: NSPasteboard, onChange: @escaping @MainActor () -> Void) {
        self.store = store; self.pasteboard = pasteboard; self.onChange = onChange
        lastChange = pasteboard.changeCount
    }

    func start() {
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        for id in (try? store.imagesWithoutThumbnail()) ?? [] {
            ocrQueue.async { [store] in
                guard let data = (try? store.reps(id))?.lazy.compactMap(Imaging.imageData).first, let strip = Imaging.strip(data) else { return }
                try? store.setThumbnail(id, strip)
            }
        }
        for id in (try? store.imagesWithoutOCR()) ?? [] { recognizeText(id) }
    }

    /// Call after this app writes to the pasteboard, so its own copy is not recorded as a new one.
    func ignoreCurrentContents() { lastChange = pasteboard.changeCount }

    func check() {
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        let app = NSWorkspace.shared.frontmostApplication
        let raw = RawCapture(items: PasteboardIO.read(pasteboard), appName: app?.localizedName, appBundleID: app?.bundleIdentifier)
        ingestQueue.async { [store, onChange] in
            guard let capture = Classifier.classify(raw) else { return }
            do {
                let id = try store.insert(capture)
                try store.prune()
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    onChange()
                    if capture.kind == .image { self.recognizeText(id) }
                } }
            } catch { NSLog("Clip History could not save a copy: \(error)") }
        }
    }

    private func recognizeText(_ id: Int64) {
        ocrQueue.async { [store, onChange] in
            guard let reps = try? store.reps(id), let data = reps.lazy.compactMap(Imaging.imageData).first else { return }
            try? store.setOCR(id, Imaging.recognizeText(data))
            DispatchQueue.main.async { MainActor.assumeIsolated { onChange() } }
        }
    }
}
