import CoreGraphics

/// Where the tabs of the tab strip sit, and what a click on the strip means. Pure geometry.
///
/// Tabs never shrink below a readable width. When they no longer fit, the strip scrolls sideways
/// instead, so a tab's close box can never grow to cover most of the tab.
public struct TabStripLayout: Equatable {
    public static let minimumTabWidth: CGFloat = 96
    public static let maximumTabWidth: CGFloat = 220
    public static let closeBoxSize: CGFloat = 16
    /// Space between a tab's left edge and its close box.
    public static let closeBoxInset: CGFloat = 8

    public let count: Int
    public let width: CGFloat
    public let height: CGFloat
    public let tabWidth: CGFloat
    /// How far the tabs are scrolled to the left. Always within what there is to scroll.
    public let scrollOffset: CGFloat

    public init(count: Int, width: CGFloat, height: CGFloat, scrollOffset: CGFloat = 0) {
        self.count = max(0, count)
        self.width = max(0, width)
        self.height = max(0, height)
        let even = self.count > 0 ? self.width / CGFloat(self.count) : 0
        self.tabWidth = self.count > 0 ? min(TabStripLayout.maximumTabWidth, max(TabStripLayout.minimumTabWidth, even)) : 0
        let furthest = max(0, tabWidth * CGFloat(self.count) - self.width)
        self.scrollOffset = min(max(scrollOffset, 0), furthest)
    }

    public var maximumScrollOffset: CGFloat { max(0, tabWidth * CGFloat(count) - width) }

    /// The tab's frame in the strip's own coordinates; it may lie partly or wholly outside the strip.
    public func tabFrame(_ index: Int) -> CGRect {
        CGRect(x: CGFloat(index) * tabWidth - scrollOffset, y: 0, width: tabWidth, height: height)
    }

    public func closeBox(_ index: Int) -> CGRect {
        let frame = tabFrame(index)
        let size = TabStripLayout.closeBoxSize
        return CGRect(x: frame.minX + TabStripLayout.closeBoxInset, y: (height - size) / 2, width: size, height: size)
    }

    public enum Hit: Equatable {
        case select(Int)
        case close(Int)
        case nothing
    }

    /// What a click at `point` does. A close box only works on tabs where it is showing.
    public func hit(at point: CGPoint, closeBoxShowingOn showing: Set<Int>) -> Hit {
        guard tabWidth > 0, point.x >= 0, point.x < width, point.y >= 0, point.y < height else { return .nothing }
        let index = Int(((point.x + scrollOffset) / tabWidth).rounded(.down))
        guard index >= 0, index < count else { return .nothing }
        if showing.contains(index) && closeBox(index).contains(point) { return .close(index) }
        return .select(index)
    }

    /// The scroll offset that brings the whole tab into view, moving as little as possible.
    public func scrollOffset(revealing index: Int) -> CGFloat {
        guard index >= 0, index < count else { return scrollOffset }
        let left = CGFloat(index) * tabWidth
        var offset = scrollOffset
        if left < offset { offset = left }
        if left + tabWidth > offset + width { offset = left + tabWidth - width }
        return min(max(offset, 0), maximumScrollOffset)
    }

    // MARK: Dragging a tab to another place

    /// Where a dragged tab may be drawn: its left edge kept inside the strip and over the row of tabs.
    public func draggedTabX(_ x: CGFloat) -> CGFloat {
        let furthest = min(width, CGFloat(count) * tabWidth - scrollOffset) - tabWidth
        return min(max(x, 0), max(0, furthest))
    }

    /// The place a dragged tab whose left edge is at `x` would take if let go: the place under its
    /// middle, so it changes places with a neighbour once it covers half of it.
    public func dropIndex(forDraggedTabAt x: CGFloat) -> Int {
        guard count > 0, tabWidth > 0 else { return 0 }
        let middle = draggedTabX(x) + tabWidth / 2 + scrollOffset
        return min(max(Int((middle / tabWidth).rounded(.down)), 0), count - 1)
    }

    /// Width at either end of the strip where holding a dragged tab scrolls the strip that way.
    public static let dragScrollZone: CGFloat = 24

    /// How far to scroll on one tick (a sixtieth of a second) while a tab is dragged with the pointer
    /// at `pointerX`: towards the end it is held near, faster the further in or past it, and not at all
    /// when there is nothing more to scroll that way.
    public func dragScrollStep(pointerX: CGFloat) -> CGFloat {
        let zone = TabStripLayout.dragScrollZone
        if pointerX < zone, scrollOffset > 0 { return -min(12, 2 + (zone - pointerX) / 4) }
        if pointerX > width - zone, scrollOffset < maximumScrollOffset { return min(12, 2 + (pointerX - width + zone) / 4) }
        return 0
    }
}
