import ClipCore
import CoreGraphics
import Observation

@MainActor @Observable final class PickerModel {
    @ObservationIgnored let store: Store
    private var items: [ClipItem] = []
    private(set) var visible: [ClipItem] = []
    private(set) var openCount = 0
    var canPaste = false
    /// Set when opening: whether the lens hangs above the text cursor, and how tall the selected entry may grow.
    var opensAbove = false
    var maxBodyHeight: CGFloat = 230
    var selectedID: Int64?
    var query = "" { didSet { if query != oldValue { refilter(); selectFirst() } } }
    var kind: ClipKind? { didSet { if kind != oldValue { refilter(); selectFirst() } } }

    init(store: Store) { self.store = store }

    var selected: ClipItem? { visible.first { $0.id == selectedID } }
    var selectedIndex: Int { visible.firstIndex { $0.id == selectedID } ?? 0 }
    /// The entries on screen: the selected one and its neighbours.
    var neighbours: ArraySlice<ClipItem> { visible[LensLayout.window(count: visible.count, selected: selectedIndex)] }
    var isFiltering: Bool { !query.isEmpty || kind != nil }

    func prepareToOpen() {
        query = ""
        kind = nil
        reload()
        selectFirst()
        openCount += 1
    }

    func reload() {
        let oldIndex = visible.firstIndex { $0.id == selectedID } ?? 0
        items = (try? store.items()) ?? []
        refilter()
        // If the selected entry is gone (deleted), stay at the same place in the list.
        if selected == nil { selectedID = visible.isEmpty ? nil : visible[min(oldIndex, visible.count - 1)].id }
    }

    func move(_ delta: Int) {
        guard !visible.isEmpty else { return }
        let index = visible.firstIndex { $0.id == selectedID } ?? 0
        selectedID = visible[min(max(index + delta, 0), visible.count - 1)].id
    }

    func cycleKind(_ delta: Int) {
        let all: [ClipKind?] = [nil] + ClipKind.allCases
        kind = all[((all.firstIndex(of: kind) ?? 0) + delta + all.count) % all.count]
    }

    private func refilter() { visible = Search.filter(items, query: query, kind: kind) }

    /// Opening lands on the latest copy, just below any pins; a search lands on its first result.
    private func selectFirst() {
        selectedID = (!query.isEmpty ? visible.first : visible.first { !$0.pinned } ?? visible.first)?.id
    }
}
