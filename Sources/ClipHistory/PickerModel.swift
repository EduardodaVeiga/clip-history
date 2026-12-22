import AppKit
import ClipCore
import Observation

@MainActor @Observable final class PickerModel {
    @ObservationIgnored let store: Store
    private var items: [ClipItem] = []
    private(set) var visible: [ClipItem] = []
    private(set) var openCount = 0
    var canPaste = false
    /// Set when opening: whether the column hangs above the text cursor, and where its nearest edge is (from the top of the
    /// panel).
    var opensAbove = false
    var columnEdge: CGFloat = 40
    var panelHeight: CGFloat = 680
    var selectedID: Int64?
    var query = "" { didSet { if query != oldValue { refilter(); selectFirst() } } }
    var kind: ClipKind? { didSet { if kind != oldValue { refilter(); selectFirst() } } }

    init(store: Store) { self.store = store }

    var selected: ClipItem? { visible.first { $0.id == selectedID } }
    var selectedIndex: Int { visible.firstIndex { $0.id == selectedID } ?? 0 }
    /// The entries on screen: the selected one and its neighbours.
    var neighbours: ArraySlice<ClipItem> { visible[hoverWindow ?? LensLayout.window(count: visible.count, selected: selectedIndex)] }

    /// While the mouse picks entries, the set of lines stays put. With a lens that never changes height, that is enough for
    /// it to always open over the pointer.
    private var hoverWindow: Range<Int>?
    /// Where things ended up, in panel coordinates from the top left. Reported by the view.
    @ObservationIgnored var lineFrames: [Int64: CGRect] = [:]
    @ObservationIgnored var columnFrame = CGRect.zero
    @ObservationIgnored private var lastMouse = CGPoint.zero

    /// Selects the line under the pointer. Lines also move under a still pointer when the lens changes, so only real movement counts.
    func hover(at point: CGPoint) {
        guard hypot(point.x - lastMouse.x, point.y - lastMouse.y) >= 2 else { return }
        let current = selectedIndex, lines = neighbours
        guard let index = lines.indices.first(where: { $0 != current && lineFrames[lines[$0].id]?.contains(point) == true }) else { return }
        lastMouse = point
        hoverWindow = lines.indices
        selectedID = lines[index].id
    }

    /// The mouse is at this point now; ignore it until it moves.
    func rest(mouse point: CGPoint) { lastMouse = point }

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
        hoverWindow = nil
        let index = visible.firstIndex { $0.id == selectedID } ?? 0
        selectedID = visible[min(max(index + delta, 0), visible.count - 1)].id
    }

    func cycleKind(_ delta: Int) {
        let all: [ClipKind?] = [nil] + ClipKind.allCases
        kind = all[((all.firstIndex(of: kind) ?? 0) + delta + all.count) % all.count]
    }

    private func refilter() {
        hoverWindow = nil
        visible = Search.filter(items, query: query, kind: kind)
    }

    /// Opening lands on the latest copy, just below any pins; a search lands on its first result.
    private func selectFirst() {
        selectedID = (!query.isEmpty ? visible.first : visible.first { !$0.pinned } ?? visible.first)?.id
    }
}
