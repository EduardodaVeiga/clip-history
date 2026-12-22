import AppKit

public enum PasteboardIO {
    public static func read(_ pasteboard: NSPasteboard) -> [[Rep]] {
        (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { Rep(type: type.rawValue, data: $0) } }
        }.filter { !$0.isEmpty }
    }

    /// Puts an entry back with every format it came with, or as plain text only.
    /// Images have no plain-text form, so they are always written as images.
    public static func write(kind: ClipKind, text: String, reps: [[Rep]], plainText: Bool, to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if plainText && kind != .image {
            pasteboard.setString(text, forType: .string)
            return
        }
        pasteboard.writeObjects(reps.map { group in
            let item = NSPasteboardItem()
            for rep in group {
                item.setData(rep.data, forType: .init(rep.type))
                if rep.type == Imaging.png, !group.contains(where: { $0.type == Imaging.tiff }),
                   let tiff = NSBitmapImageRep(data: rep.data)?.tiffRepresentation {
                    item.setData(tiff, forType: .tiff)
                }
            }
            return item
        })
    }
}
