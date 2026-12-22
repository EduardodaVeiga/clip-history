import AppKit
import ClipCore
import SwiftUI

extension ClipKind {
    var label: String {
        switch self {
        case .text: "Text"; case .image: "Images"; case .file: "Files"; case .link: "Links"; case .color: "Colors"
        }
    }
    var symbol: String {
        switch self {
        case .text: "text.alignleft"; case .image: "photo"; case .file: "doc"; case .link: "link"; case .color: "paintpalette"
        }
    }
}

/// A slim column of recent copies. The selected one swells into a lens that shows its contents; the rest shrink with distance.
/// Neither the lens nor the column ever changes size.
struct PickerView: View {
    /// Search row, lens and seven lines, with their spacing.
    static let height: CGFloat = 14 + 26 + 5 + (Lens.height + 8) + 7 * 24 + 8 * 3 + 14
    private static let columnWidth: CGFloat = 400

    @Bindable var model: PickerModel
    let send: (PickerCommand) -> Void
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Kept on screen even when there is little room on either side of the text cursor.
        let top = model.opensAbove ? model.columnEdge - Self.height : model.columnEdge
        column
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")) } action: { model.columnFrame = $0 }
            .padding(.top, max(8, min(top, model.panelHeight - Self.height - 8)))
            .frame(width: PickerPanel.size.width, height: model.panelHeight, alignment: .top)
            .coordinateSpace(.named("panel"))
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: model.selectedID)
        .onAppear { searching = true }
        .onChange(of: model.openCount) { searching = true }
    }

    private var column: some View {
        VStack(spacing: 3) {
            searchRow.padding(.bottom, 5)
            if model.visible.isEmpty { empty }
            let index = model.selectedIndex
            let neighbours = model.neighbours
            ForEach(Array(zip(neighbours.indices, neighbours)), id: \.1.id) { i, item in
                if i == index {
                    Lens(item: item, store: model.store, canPaste: model.canPaste)
                        .contentShape(.rect(cornerRadius: 30))
                        .onTapGesture { send(.paste(plain: false)) }
                        .padding(.vertical, 4)
                        .zIndex(1)
                } else {
                    Line(item: item, distance: abs(i - index))
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("panel")).insetBy(dx: 0, dy: -1.5) } action: { model.lineFrames[item.id] = $0 }
                        .onTapGesture { model.selectedID = item.id }
                }
            }
        }
        .padding(.vertical, 14)
        .frame(width: PickerPanel.width, height: Self.height, alignment: .top)
        .background {
            // The tint keeps small text readable over busy windows.
            Color.clear.frame(width: Self.columnWidth)
                .glassEffect(.regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.5)), in: .rect(cornerRadius: 28))
                .shadow(color: .black.opacity(0.16), radius: 16, y: 6)
        }
    }

    private var searchRow: some View {
        HStack(spacing: 8) {
            TextField("Search \(model.visible.count) \(model.kind?.label.lowercased() ?? "copies")", text: $model.query)
                .textFieldStyle(.plain).font(.system(size: 14)).focused($searching)
            ForEach([nil] + ClipKind.allCases, id: \.self) { kind in
                let on = model.kind == kind
                Button { model.kind = kind } label: {
                    Image(systemName: kind?.symbol ?? "tray.full").font(.system(size: 11.5, weight: on ? .bold : .regular))
                        .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary.opacity(0.7)))
                        .frame(width: 24, height: 22).background(on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain).focusable(false).help(kind?.label ?? "Everything")
                .accessibilityLabel(kind?.label ?? "Everything").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(width: Self.columnWidth - 48, height: 26)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.isFiltering ? "No copies match" : "Nothing copied yet").font(.system(size: 17, weight: .medium))
            Text(model.isFiltering ? "Try another word, or press Tab to change the type." : "Copy something and it will show up here.")
                .font(.system(size: 13)).foregroundStyle(.primary.opacity(0.7))
        }
        .frame(width: Self.columnWidth - 48, alignment: .leading).padding(.vertical, 12)
    }
}

/// An entry near the lens: one line, smaller the further away it is.
private struct Line: View {
    let item: ClipItem
    let distance: Int

    var body: some View {
        let step = min(distance, 4) - 1
        let size: CGFloat = [15.5, 14, 12.5, 11.5][step]
        HStack(spacing: 9) {
            if let color = item.kind == .color ? Classifier.parseColor(item.text) : nil {
                Capsule().fill(Color(nsColor: color)).strokeBorder(.primary.opacity(0.15)).frame(width: 60, height: size)
                Text(item.title)
            } else if item.kind == .image, let data = item.thumbnail, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill().frame(height: 22).frame(maxWidth: .infinity).clipShape(.capsule)
            } else {
                Text(item.kind == .link ? item.title.replacing(#/^https?:\/\/(www\.)?/#, with: "") : item.title).lineLimit(1)
            }
            Spacer(minLength: 0)
            if item.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).accessibilityLabel("Pinned") }
        }
        .font(.system(size: size, weight: .medium)).foregroundStyle(.primary.opacity([0.95, 0.85, 0.75, 0.68][step]))
        .frame(width: 352, height: 24).contentShape(.rect)
        .accessibilityElement(children: .ignore).accessibilityLabel(item.title)
    }
}

/// The selected entry. Always the same height, whatever it holds.
private struct Lens: View {
    let item: ClipItem
    let store: Store
    let canPaste: Bool
    static let bodyHeight: CGFloat = 120
    static let height = 18 + bodyHeight + 11 + 16 + 18
    private let maxHeight = Self.bodyHeight
    @State private var image: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            content.frame(maxWidth: .infinity, alignment: .leading).frame(height: Self.bodyHeight).clipped()
            HStack(spacing: 6) {
                if item.pinned { Image(systemName: "pin.fill").accessibilityLabel("Pinned") }
                Text(source).lineLimit(1)
                Spacer()
                Text(canPaste ? "Enter to paste" : "Enter to copy")
            }
            .font(.system(size: 12.5)).foregroundStyle(.primary.opacity(0.7)).frame(height: 16)
        }
        .padding(.horizontal, 26).padding(.vertical, 18).frame(width: PickerPanel.width)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.55), in: .rect(cornerRadius: 30))
        .glassEffect(.regular.tint(Color(nsColor: .textBackgroundColor).opacity(0.6)), in: .rect(cornerRadius: 30))
        .shadow(color: .black.opacity(0.22), radius: 16, y: 7)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isSelected)
        .task(id: item.id) {
            guard item.kind == .image else { return }
            let (store, id) = (store, item.id)
            image = await Task.detached {
                (try? store.reps(id))?.lazy.compactMap(Imaging.imageData).first.flatMap { Imaging.cgImage($0, maxPixels: 1000) }
            }.value
        }
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .text:
            let long = item.characterCount > 220 || item.text.prefix(2000).filter(\.isNewline).count > 4
            // Short copies are set larger, so they fill the lens instead of floating in it.
            let short = item.characterCount <= 36 && !item.text.contains(where: \.isNewline)
            let size: CGFloat = long ? 14 : short ? 24 : 19, spacing: CGFloat = long ? 3 : 4
            Text(item.text.prefix(3000).trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: size, weight: long ? .regular : .medium)).lineSpacing(spacing)
                .lineLimit(max(2, Int((maxHeight + spacing) / (size * 1.2 + spacing)))).fixedSize(horizontal: false, vertical: true)
        case .link:
            VStack(alignment: .leading, spacing: 4) {
                Text(URL(string: item.text)?.host() ?? item.text).font(.system(size: 24, weight: .medium)).lineLimit(1)
                Text(item.text).font(.system(size: 13)).lineLimit(3).foregroundStyle(.primary.opacity(0.75))
            }
        case .color:
            VStack(alignment: .leading, spacing: 10) {
                RoundedRectangle(cornerRadius: 16).fill(Color(nsColor: Classifier.parseColor(item.text) ?? .clear))
                    .strokeBorder(.primary.opacity(0.12)).frame(height: maxHeight - 34)
                Text(item.text).font(.system(size: 19, weight: .medium))
            }
        case .image:
            // The space is reserved from the stored size, so nothing jumps when the picture arrives.
            let fit = min(468 / CGFloat(max(item.width, 1)), maxHeight / CGFloat(max(item.height, 1)), 1)
            ZStack {
                if let image { Image(decorative: image, scale: 1).resizable() } else { Color.primary.opacity(0.06) }
            }
            .frame(width: max(CGFloat(item.width) * fit, 24), height: max(CGFloat(item.height) * fit, 24)).clipShape(.rect(cornerRadius: 14))
        case .file:
            let shown = max(1, min(item.filePaths.count > 2 ? 2 : 4, Int(maxHeight / 44)))
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(item.filePaths.prefix(shown).enumerated()), id: \.offset) { _, path in
                    HStack(spacing: 11) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text((path as NSString).lastPathComponent).font(.system(size: 17, weight: .medium)).lineLimit(1)
                            Text(FileManager.default.fileExists(atPath: path)
                                 ? ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
                                 : "Moved or deleted since you copied it")
                                .font(.system(size: 12.5)).lineLimit(1).foregroundStyle(.primary.opacity(0.7))
                        }
                    }
                }
                if item.filePaths.count > shown { Text("and \(item.filePaths.count - shown) more").font(.system(size: 13)) }
            }
        }
    }

    private var source: String {
        let when = Date.now.timeIntervalSince(item.copiedAt) < 60 ? "just now" : item.copiedAt.formatted(.relative(presentation: .named))
        var parts = [item.appName, when].compactMap { $0 }
        if item.kind == .image { parts.append("\(item.width) × \(item.height)") }
        if item.kind == .text && item.characterCount > 220 { parts.append("\(item.characterCount.formatted()) characters") }
        return parts.joined(separator: ", ")
    }
}
