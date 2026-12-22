import AppKit
import ClipCore
import SwiftUI

struct PreviewPane: View {
    let item: ClipItem
    let store: Store
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 0) {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().opacity(0.6)
            details.padding(.horizontal, 18).padding(.vertical, 12)
        }
        .task(id: item.id) {
            image = nil
            guard item.kind == .image else { return }
            let (store, id) = (store, item.id)
            let loaded = await Task.detached {
                (try? store.reps(id))?.lazy.compactMap(Imaging.imageData).first.flatMap { Imaging.cgImage($0, maxPixels: 1200) }
            }.value
            if !Task.isCancelled { image = loaded }
        }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 10)).shadow(color: .black.opacity(0.18), radius: 8, y: 3).padding(18)
            } else { Color.clear }
        case .color:
            RoundedRectangle(cornerRadius: 20).fill(Color(nsColor: Classifier.parseColor(item.text) ?? .clear))
                .strokeBorder(.primary.opacity(0.15)).frame(width: 150, height: 150)
                .overlay(alignment: .bottom) { Text(item.text).font(.title3.monospaced()).offset(y: 34) }
                .padding(.bottom, 34)
        case .file:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(item.filePaths.enumerated()), id: \.offset) { _, path in
                        HStack(spacing: 12) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text((path as NSString).lastPathComponent).fontWeight(.medium)
                                Text(FileManager.default.fileExists(atPath: path)
                                     ? ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
                                     : "This file has been moved or deleted")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
        case .text, .link:
            ScrollView {
                Text(item.text.prefix(20_000)).font(item.kind == .link ? .title3 : .body)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            .id(item.id)
        }
    }

    private var details: some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
            if let app = item.appName {
                GridRow {
                    label("From")
                    HStack(spacing: 6) {
                        if let id = item.appBundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 16, height: 16)
                        }
                        Text(app)
                    }
                }
            }
            GridRow { label("Copied"); Text(item.copiedAt.formatted(date: .abbreviated, time: .shortened)) }
            GridRow { label("Size"); Text(size) }
        }
        .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ s: String) -> some View { Text(s).foregroundStyle(.primary.opacity(0.65)) }

    private var size: String {
        switch item.kind {
        case .image: "\(item.width) × \(item.height) · " + Int64(item.byteCount).formatted(.byteCount(style: .file))
        case .file: item.filePaths.count == 1 ? "1 file" : "\(item.filePaths.count) files"
        default: item.characterCount == 1 ? "1 character" : "\(item.characterCount.formatted()) characters"
        }
    }
}
