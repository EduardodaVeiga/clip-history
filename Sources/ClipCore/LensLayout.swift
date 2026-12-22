import Foundation

/// The arithmetic behind the picker: which entries surround the lens, and where on screen it goes.
public enum LensLayout {
    /// Entries to show: the selected one with up to three before it, filled up to `total` where the list allows.
    public static func window(count: Int, selected: Int, total: Int = 8) -> Range<Int> {
        let start = max(0, min(selected - 3, count - total))
        return start..<min(count, start + total)
    }

    public struct Place: Equatable {
        /// Left edge, and the edge nearest the cursor (top edge when below it, bottom edge when above).
        public var x: CGFloat
        public var edge: CGFloat
        public var above: Bool
        /// Height available from that edge to the end of the screen.
        public var room: CGFloat
    }

    /// Prefers just below the cursor; goes above when there is too little room. Coordinates have their origin at the bottom left.
    public static func place(cursor: CGRect, screen: CGRect, width: CGFloat, wanted: CGFloat, gap: CGFloat = 10) -> Place {
        let x = max(screen.minX + gap, min(cursor.minX - 28, screen.maxX - width - gap))
        let below = min(cursor.minY, screen.maxY) - gap - screen.minY, above = screen.maxY - max(cursor.maxY, screen.minY) - gap
        if below >= wanted || below >= above { return Place(x: x, edge: screen.minY + below, above: false, room: below) }
        return Place(x: x, edge: screen.maxY - above, above: true, room: above)
    }
}
