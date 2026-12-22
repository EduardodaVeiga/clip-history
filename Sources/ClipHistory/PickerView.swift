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

struct PickerView: View {
    @Bindable var model: PickerModel
    let send: (PickerCommand) -> Void
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(.secondary)
                TextField("Search clipboard history", text: $model.query)
                    .textFieldStyle(.plain).font(.title2).focused($searching)
            }
            .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)

            HStack(spacing: 6) {
                filter(nil, "All", "tray.full")
                ForEach(ClipKind.allCases, id: \.self) { filter($0, $0.label, $0.symbol) }
                Spacer()
            }
            .padding(.horizontal, 16).padding(.bottom, 12)

            Divider().opacity(0.6)
            if model.visible.isEmpty { empty } else {
                HStack(spacing: 0) {
                    list.frame(width: 340)
                    Divider().opacity(0.6)
                    if let item = model.selected {
                        PreviewPane(item: item, store: model.store).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            Divider().opacity(0.6)
            footer
        }
        .frame(width: PickerPanel.size.width, height: PickerPanel.size.height)
        // The tint keeps small text readable over busy windows.
        .glassEffect(.regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.45)), in: .rect(cornerRadius: 28))
        .clipShape(.rect(cornerRadius: 28))
        .onAppear { searching = true }
        .onChange(of: model.openCount) { searching = true }
    }

    private func filter(_ kind: ClipKind?, _ label: String, _ symbol: String) -> some View {
        let on = model.kind == kind
        return Button { model.kind = kind } label: {
            Label(label, systemImage: symbol).font(.callout.weight(on ? .semibold : .regular))
                .padding(.horizontal, 11).padding(.vertical, 5)
                .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .background(on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.07)), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let firstRecent = model.visible.first { !$0.pinned }?.id
                    let hasPins = model.visible.first?.pinned == true
                    ForEach(model.visible) { item in
                        if hasPins && item.id == model.visible.first?.id { header("Pinned") }
                        if hasPins && item.id == firstRecent { header("Recent") }
                        ClipRow(item: item, selected: item.id == model.selectedID)
                            .id(item.id)
                            .onTapGesture { model.selectedID = item.id }
                            .simultaneousGesture(TapGesture(count: 2).onEnded { model.selectedID = item.id; send(.paste(plain: false)) })
                    }
                }
                .padding(8)
            }
            .onChange(of: model.selectedID) { _, id in if let id { proxy.scrollTo(id) } }
            .onChange(of: model.openCount) { if let id = model.selectedID { proxy.scrollTo(id) } }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.caption.weight(.semibold)).foregroundStyle(.primary.opacity(0.65))
            .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 2)
    }

    private var empty: some View {
        ContentUnavailableView(model.isFiltering ? "No matches" : "Nothing copied yet",
                               systemImage: model.isFiltering ? "magnifyingglass" : "clipboard",
                               description: Text(model.isFiltering ? "Try another word or type." : "Copy something and it will show up here."))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 16) {
            hint("↩", model.canPaste ? "Paste" : "Copy")
            hint("⇧↩", model.canPaste ? "Paste plain" : "Copy plain")
            if model.canPaste { hint("⌘↩", "Copy") }
            hint("⌘P", model.selected?.pinned == true ? "Unpin" : "Pin")
            hint("⌘⌫", "Delete")
            hint("⇥", "Type")
            Spacer()
            Text("\(model.visible.count) item\(model.visible.count == 1 ? "" : "s")").monospacedDigit()
        }
        .font(.caption).foregroundStyle(.primary.opacity(0.7))
        .padding(.horizontal, 20).padding(.vertical, 11)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            Text(key).padding(.horizontal, 5).padding(.vertical, 2).background(.primary.opacity(0.08), in: .rect(cornerRadius: 5))
            Text(label)
        }
    }
}

private struct ClipRow: View {
    let item: ClipItem
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1).truncationMode(.tail)
                Text([item.appName, item.copiedAt.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).lineLimit(1)
                    .foregroundStyle(selected ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.primary.opacity(0.65)))
            }
            Spacer(minLength: 0)
            if item.pinned { Image(systemName: "pin.fill").font(.caption) }
        }
        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
        .contentShape(.rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var icon: some View {
        if let data = item.thumbnail, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill().frame(width: 30, height: 30).clipShape(.rect(cornerRadius: 7))
        } else if item.kind == .color, let color = Classifier.parseColor(item.text) {
            RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: color)).strokeBorder(.primary.opacity(0.15))
        } else if item.kind == .file, let path = item.filePaths.first {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
        } else {
            Image(systemName: item.kind.symbol).font(.system(size: 14))
                .frame(width: 30, height: 30).background(.primary.opacity(0.08), in: .rect(cornerRadius: 7))
        }
    }
}
