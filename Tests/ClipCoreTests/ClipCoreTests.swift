import AppKit
import Foundation
import Testing
@testable import ClipCore

func rep(_ type: String, _ s: String) -> Rep { Rep(type: type, data: Data(s.utf8)) }
func textCapture(_ s: String) -> Capture { Classifier.classify(RawCapture(items: [[rep("public.utf8-plain-text", s)]]))! }
func kind(_ reps: Rep...) -> ClipKind? { Classifier.classify(RawCapture(items: [reps]))?.kind }
func tempStore() throws -> Store {
    try Store(directory: FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID())"))
}
func picture(_ text: String = "") -> NSBitmapImageRep {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 800, height: 200).fill()
    (text as NSString).draw(at: NSPoint(x: 40, y: 60), withAttributes: [.font: NSFont.systemFont(ofSize: 60), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    return r
}

@Suite struct ClassifierTests {
    let png = Rep(type: "public.png", data: picture().representation(using: .png, properties: [:])!)

    @Test func kinds() {
        let u = "public.utf8-plain-text"
        #expect(kind(rep(u, "hello")) == .text)
        #expect(kind(rep(u, "https://example.com/a?b=c")) == .link)
        #expect(kind(rep(u, "see https://example.com now")) == .text)
        #expect(kind(rep(u, "#FF6A00")) == .color)
        #expect(kind(rep(u, "rgba(10, 20, 30, 0.5)")) == .color)
        #expect(kind(rep(u, "#123")) == .text)
        #expect(kind(rep(u, "  \n ")) == nil)
        #expect(kind(png) == .image)
    }
    @Test func finderCopyIsAFile() {
        #expect(kind(rep("public.file-url", "file:///tmp/a%20b.txt"), rep("public.utf8-plain-text", "a b.txt"), png) == .file)
        let two = Classifier.classify(RawCapture(items: [[rep("public.file-url", "file:///tmp/a%20b.txt")], [rep("public.file-url", "file:///tmp/c")]]))
        #expect(two?.text == "/tmp/a b.txt\n/tmp/c")
    }
    @Test func browserImageIsAnImageButCellsAreText() {
        #expect(kind(png, rep("public.utf8-plain-text", "https://example.com/x.png")) == .image)
        #expect(kind(png, rep("public.utf8-plain-text", "Total\t42")) == .text)
    }
}

@Suite struct StoreTests {
    @Test func recopyMovesToTopAndKeepsPin() throws {
        let store = try tempStore()
        let a = try store.insert(textCapture("a"), at: .init(timeIntervalSince1970: 1))
        try store.insert(textCapture("b"), at: .init(timeIntervalSince1970: 2))
        #expect(try store.items().map(\.text) == ["b", "a"])
        #expect(try store.insert(textCapture("a"), at: .init(timeIntervalSince1970: 3)) == a)
        #expect(try store.items().map(\.text) == ["a", "b"])
        try store.setPinned(a, true)
        try store.insert(textCapture("a"), at: .init(timeIntervalSince1970: 4))
        #expect(try store.items().filter(\.pinned).map(\.id) == [a])
    }
    @Test func pruneKeepsPins() throws {
        let store = try tempStore()
        let now = Date.now
        let old = try store.insert(textCapture("old pin"), at: now.addingTimeInterval(-90 * 86400))
        try store.setPinned(old, true)
        try store.insert(textCapture("old"), at: now.addingTimeInterval(-31 * 86400))
        for i in 0..<5 { try store.insert(textCapture("n\(i)"), at: now.addingTimeInterval(Double(i))) }
        try store.prune(now: now, maxCount: 3)
        #expect(try store.items().map(\.text) == ["old pin", "n4", "n3", "n2"])
    }
    @Test func deleteAndClear() throws {
        let store = try tempStore()
        let a = try store.insert(textCapture("a")), b = try store.insert(textCapture("b"))
        try store.insert(textCapture("c"))
        try store.setPinned(a, true)
        try store.delete(b)
        #expect(try store.reps(b).isEmpty)
        try store.clear(includingPinned: false)
        #expect(try store.items().map(\.text) == ["a"])
        try store.clear(includingPinned: true)
        #expect(try store.items().isEmpty)
    }
    @Test func longTextIsStoredInFullAndFileIsPrivate() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID())")
        let store = try Store(directory: dir)
        let long = String(repeating: "é", count: 150_000)
        let id = try store.insert(textCapture(long))
        #expect(try store.items()[0].text.count == 100_000)
        #expect(try store.fullText(id) == long)
        let mode = try FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("history.sqlite").path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }
}

@Suite struct SearchTests {
    @Test func matchesWordsAccentsAndImageText() throws {
        let store = try tempStore()
        try store.insert(textCapture("São Paulo office address"))
        let image = try store.insert(Classifier.classify(RawCapture(items: [[Rep(type: "public.tiff", data: picture().tiffRepresentation!)]]))!)
        try store.setOCR(image, "Invoice 8841")
        let items = try store.items()
        #expect(Search.filter(items, query: "address sao", kind: nil).count == 1)
        #expect(Search.filter(items, query: "invoice", kind: nil).map(\.kind) == [.image])
        #expect(Search.filter(items, query: "invoice", kind: .text).isEmpty)
        #expect(Search.filter(items, query: "", kind: nil).count == 2)
    }
}

@Suite struct PasteboardTests {
    @Test func richTextRoundTrip() throws {
        let pb = NSPasteboard(name: .init("clip-test-\(UUID())")); defer { pb.releaseGlobally() }
        pb.clearContents()
        let item = NSPasteboardItem()
        item.setString("bold", forType: .string)
        item.setString("<b>bold</b>", forType: .html)
        pb.writeObjects([item])
        let store = try tempStore()
        let id = try store.insert(Classifier.classify(RawCapture(items: PasteboardIO.read(pb)))!)
        PasteboardIO.write(kind: .text, text: "bold", reps: try store.reps(id), plainText: false, to: pb)
        #expect(pb.string(forType: .html) == "<b>bold</b>")
        #expect(pb.string(forType: .string) == "bold")
        PasteboardIO.write(kind: .text, text: "bold", reps: try store.reps(id), plainText: true, to: pb)
        #expect(pb.string(forType: .html) == nil)
        #expect(pb.string(forType: .string) == "bold")
    }
    @Test func imageAndFilesRoundTrip() throws {
        let pb = NSPasteboard(name: .init("clip-test-\(UUID())")); defer { pb.releaseGlobally() }
        let shot = Classifier.classify(RawCapture(items: [[Rep(type: "public.tiff", data: picture().tiffRepresentation!)]]))!
        #expect(shot.items[0].map(\.type) == ["public.png"])
        #expect(shot.width == 800 && shot.thumbnail != nil)
        PasteboardIO.write(kind: .image, text: "", reps: shot.items, plainText: true, to: pb)
        #expect(pb.data(forType: .png) != nil && pb.data(forType: .tiff) != nil)

        pb.clearContents()
        pb.writeObjects([URL(fileURLWithPath: "/tmp/a b") as NSURL, URL(fileURLWithPath: "/tmp/c") as NSURL])
        let files = Classifier.classify(RawCapture(items: PasteboardIO.read(pb)))!
        PasteboardIO.write(kind: .file, text: files.text, reps: files.items, plainText: false, to: pb)
        let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL]
        #expect(urls?.map(\.path) == ["/tmp/a b", "/tmp/c"])
    }
    @Test func readsTextInImages() {
        let data = picture("Invoice 8841").representation(using: .png, properties: [:])!
        #expect(Imaging.recognizeText(data).contains("8841"))
    }
}

@Suite struct LensLayoutTests {
    @Test func windowFollowsTheSelection() {
        #expect(LensLayout.window(count: 0, selected: 0).isEmpty)
        #expect(LensLayout.window(count: 4, selected: 3) == 0..<4)
        #expect(LensLayout.window(count: 50, selected: 0) == 0..<9)
        #expect(LensLayout.window(count: 50, selected: 20) == 17..<26)
        #expect(LensLayout.window(count: 50, selected: 49) == 41..<50)
    }
    @Test func opensBelowThenAboveAndStaysOnScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)
        func place(_ x: CGFloat, _ y: CGFloat) -> LensLayout.Place {
            LensLayout.place(cursor: CGRect(x: x, y: y, width: 1, height: 20), screen: screen, width: 520, wanted: 560)
        }
        #expect(place(400, 700) == .init(x: 372, edge: 690, above: false, room: 690))
        #expect(place(400, 100) == .init(x: 372, edge: 130, above: true, room: 770))
        #expect(place(1490, 700).x == 970)
        #expect(place(0, 700).x == 10)
    }
}

@Suite struct StripTests {
    @Test func imagesGetAWideStripAndOldOnesAreRefreshed() throws {
        let png = picture().representation(using: .png, properties: [:])!
        let capture = Classifier.classify(RawCapture(items: [[Rep(type: "public.png", data: png)]]))!
        let strip = NSBitmapImageRep(data: capture.thumbnail!)!
        #expect(strip.pixelsWide == 680 && strip.pixelsHigh == 52)
        let store = try tempStore()
        var old = capture
        old.thumbnail = nil
        let id = try store.insert(old)
        #expect(try store.imagesWithoutThumbnail() == [id])
        try store.setThumbnail(id, capture.thumbnail!)
        #expect(try store.imagesWithoutThumbnail().isEmpty)
        #expect(try store.items()[0].thumbnail == capture.thumbnail)
    }
}
