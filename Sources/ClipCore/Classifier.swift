import AppKit
import CryptoKit
import UniformTypeIdentifiers

public enum Classifier {
    /// Returns nil when there is nothing worth keeping (blank text, or only formats we cannot show).
    public static func classify(_ raw: RawCapture) -> Capture? {
        let items = raw.items.map(Imaging.compactImages)
        func make(_ kind: ClipKind, _ text: String, _ identity: Data) -> Capture {
            var hasher = SHA256()
            hasher.update(data: Data(kind.rawValue.utf8))
            hasher.update(data: identity)
            let hash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            return Capture(kind: kind, text: text, hash: hash, items: items,
                           appName: raw.appName, appBundleID: raw.appBundleID)
        }

        // Finder also supplies the name and an icon, so files are checked first.
        let paths = items.compactMap(filePath)
        if !paths.isEmpty {
            let joined = paths.joined(separator: "\n")
            return make(.file, joined, Data(joined.utf8))
        }

        let text = items.compactMap(plainText).joined(separator: "\n")
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Browsers add the address when copying an image; spreadsheets add a picture when copying cells.
        if trimmed.isEmpty || isLink(trimmed), let image = items.lazy.compactMap(Imaging.imageData).first {
            var capture = make(.image, "", image)
            let size = Imaging.pixelSize(image)
            capture.width = size.width
            capture.height = size.height
            capture.thumbnail = Imaging.thumbnail(image, maxPixels: 160)
            return capture
        }

        if trimmed.isEmpty {
            guard let hex = items.lazy.compactMap(colorHex).first else { return nil }
            return make(.color, hex, Data(hex.utf8))
        }
        if parseColor(trimmed) != nil { return make(.color, trimmed, Data(trimmed.utf8)) }
        if isLink(trimmed) { return make(.link, trimmed, Data(trimmed.utf8)) }
        return make(.text, text, Data(text.utf8))
    }

    static func filePath(_ reps: [Rep]) -> String? {
        guard let rep = reps.first(where: { $0.type == "public.file-url" }),
              let string = String(data: rep.data, encoding: .utf8),
              let url = URL(string: string.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))), url.isFileURL
        else { return nil }
        return ((url as NSURL).filePathURL ?? url).path
    }

    static func plainText(_ reps: [Rep]) -> String? {
        func data(_ type: String) -> Data? { reps.first { $0.type == type }?.data }
        if let d = data("public.utf8-plain-text") { return String(decoding: d, as: UTF8.self) }
        if let d = data("public.utf16-external-plain-text"), let s = String(data: d, encoding: .utf16) { return s }
        if let d = data("public.utf16-plain-text"), let s = String(data: d, encoding: .utf16LittleEndian) { return s }
        if let d = data("public.rtf"), let s = NSAttributedString(rtf: d, documentAttributes: nil) { return s.string }
        if let d = data("public.url") { return String(data: d, encoding: .utf8) }
        return nil
    }

    static func colorHex(_ reps: [Rep]) -> String? {
        guard let rep = reps.first(where: { $0.type == NSPasteboard.PasteboardType.color.rawValue }),
              let color = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: rep.data),
              let c = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.redComponent), byte(c.greenComponent), byte(c.blueComponent))
    }

    static func isLink(_ s: String) -> Bool {
        guard s.count < 8000, !s.contains(where: \.isWhitespace), let url = URL(string: s),
              let scheme = url.scheme?.lowercased(), let host = url.host() else { return false }
        return ["http", "https"].contains(scheme) && !host.isEmpty
    }

    /// Understands #RGB, #RGBA, #RRGGBB, #RRGGBBAA, rgb(…) and rgba(…).
    public static func parseColor(_ string: String) -> NSColor? {
        let s = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard s.count <= 40 else { return nil }
        if s.hasPrefix("#") {
            var hex = String(s.dropFirst())
            guard hex.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            if hex.count == 3 || hex.count == 4 {
                // "#123" is far more often a ticket number than a colour.
                guard hex.contains(where: \.isLetter) else { return nil }
                hex = hex.map { "\($0)\($0)" }.joined()
            }
            if hex.count == 6 { hex += "ff" }
            guard hex.count == 8, let v = UInt32(hex, radix: 16) else { return nil }
            func part(_ shift: UInt32) -> CGFloat { CGFloat((v >> shift) & 0xff) / 255 }
            return NSColor(srgbRed: part(24), green: part(16), blue: part(8), alpha: part(0))
        }
        guard let m = s.wholeMatch(of: #/rgba?\(\s*(\d{1,3})[\s,]+(\d{1,3})[\s,]+(\d{1,3})(?:[\s,\/]+(\d*\.?\d+)(%?))?\s*\)/#),
              let r = Double(m.1), let g = Double(m.2), let b = Double(m.3), max(r, g, b) <= 255 else { return nil }
        var a = m.4.flatMap { Double($0) } ?? 1
        if m.5 == "%" { a /= 100 }
        return NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: min(a, 1))
    }
}
