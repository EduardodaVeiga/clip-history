import Foundation

public enum ClipKind: String, CaseIterable, Sendable {
    case text, image, file, link, color
}

/// One format of one pasteboard item, exactly as the source app provided it.
public struct Rep: Equatable, Sendable {
    public var type: String
    public var data: Data
    public init(type: String, data: Data) { self.type = type; self.data = data }
}

/// What was read from the pasteboard. The outer array is one entry per pasteboard item (several files, for example).
public struct RawCapture: Sendable {
    public var items: [[Rep]]
    public var appName: String?
    public var appBundleID: String?
    public init(items: [[Rep]], appName: String? = nil, appBundleID: String? = nil) {
        self.items = items; self.appName = appName; self.appBundleID = appBundleID
    }
}

/// A capture that has been classified and is ready to store.
public struct Capture: Sendable {
    public var kind: ClipKind
    public var text: String
    public var hash: String
    public var items: [[Rep]]
    public var appName: String?
    public var appBundleID: String?
    public var width = 0
    public var height = 0
    public var thumbnail: Data?
}

public struct ClipItem: Identifiable, Equatable, Sendable {
    public var id: Int64
    public var kind: ClipKind
    /// Start of the text; very long copies are cut here but stored in full.
    public var text: String
    public var ocr: String?
    public var appName: String?
    public var appBundleID: String?
    public var copiedAt: Date
    public var pinned: Bool
    public var byteCount: Int
    public var characterCount: Int
    public var width: Int
    public var height: Int
    public var thumbnail: Data?

    public var filePaths: [String] { kind == .file ? text.components(separatedBy: "\n") : [] }

    public var title: String {
        switch kind {
        case .image:
            return width > 0 ? "Image \(width) × \(height)" : "Image"
        case .file:
            let names = filePaths.map { ($0 as NSString).lastPathComponent }
            return names.count == 1 ? names[0] : "\(names.count) files: " + names.joined(separator: ", ")
        default:
            let line = text.prefix(2000).split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
            return String((line ?? "").prefix(200))
        }
    }
}
