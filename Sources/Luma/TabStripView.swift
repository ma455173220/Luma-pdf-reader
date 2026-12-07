import AppKit
import LumaCore

/// The app's own tab strip: one entry per open document, painted directly.
///
/// The system's window tabs are not used because each of them keeps a whole window's worth of
/// picture in memory (see ADR 0001). Where the tabs sit and what a click means is worked out by
/// `TabStripLayout`; this view only paints and forwards.
final class TabStripView: NSView {
    static let height: CGFloat = 30

    var titles: [String] = [] {
        didSet {
            // A tab opened or closed meanwhile (from the keyboard or the menu): the drag is off.
            if titles.count != oldValue.count { endDrag() }
            settle()
        }
    }
    var selectedIndex = 0 { didSet { reveal(selectedIndex) } }
    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?
    /// A tab was dragged from the first place to the second.
    var onMove: ((Int, Int) -> Void)?

    private var hoveredIndex: Int? { didSet { if hoveredIndex != oldValue { needsDisplay = true } } }
    private var scrollOffset: CGFloat = 0

    /// A tab held down: `grip` is where in the tab it was taken, `pointerX` where the pointer is now.
    /// It only starts moving once the pointer has gone a few points, so a click stays a click.
    private struct Drag {
        let index: Int
        let start: NSPoint
        let grip: CGFloat
        var pointerX: CGFloat
        var moving = false
        var target: Int
    }
    private var drag: Drag?
    /// Scrolls the strip while a dragged tab is held near either end.
    private var dragScroller: Timer?
    static let dragThreshold: CGFloat = 5

    override var isFlipped: Bool { true }

    private var layout: TabStripLayout {
        TabStripLayout(count: titles.count, width: bounds.width, height: bounds.height, scrollOffset: scrollOffset)
    }

    /// Tabs on which the close box is showing, and therefore clickable.
    private var closeBoxShowing: Set<Int> {
        if let drag, drag.moving { return [drag.index] }
        var showing: Set<Int> = [selectedIndex]
        if let hoveredIndex { showing.insert(hoveredIndex) }
        return showing
    }

    private func settle() {
        scrollOffset = layout.scrollOffset
        needsDisplay = true
    }

    private func reveal(_ index: Int) {
        scrollOffset = layout.scrollOffset(revealing: index)
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        reveal(selectedIndex)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()

        let layout = self.layout
        let showing = closeBoxShowing
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        paragraph.alignment = .center
        let moving = drag.flatMap { $0.moving ? $0 : nil }
        for index in titles.indices where index != moving?.index {
            // While a tab is dragged, the others stand where they will be if it is let go now.
            let place = moving.map { TabList.place(of: index, movingFrom: $0.index, to: $0.target) } ?? index
            drawTab(index, in: layout.tabFrame(place), closeBox: showing.contains(index), paragraph: paragraph)
        }
        // The dragged tab follows the pointer, over the others.
        if let moving {
            let x = layout.draggedTabX(moving.pointerX - moving.grip)
            let frame = NSRect(x: x, y: 0, width: layout.tabWidth, height: bounds.height)
            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 4), xRadius: 6, yRadius: 6).fill()
            drawTab(moving.index, in: frame, closeBox: true, paragraph: paragraph, lifted: true)
        }
    }

    private func drawTab(_ index: Int, in frame: NSRect, closeBox: Bool, paragraph: NSParagraphStyle, lifted: Bool = false) {
        guard frame.intersects(bounds), titles.indices.contains(index) else { return }
        let title = titles[index]
        let selected = index == selectedIndex
        if selected || lifted {
            NSColor.labelColor.withAlphaComponent(lifted ? 0.14 : 0.08).setFill()
            NSBezierPath(roundedRect: frame.insetBy(dx: 3, dy: 4), xRadius: 6, yRadius: 6).fill()
        }
        if closeBox {
            let size = TabStripLayout.closeBoxSize
            let box = NSRect(x: frame.minX + TabStripLayout.closeBoxInset, y: (bounds.height - size) / 2, width: size, height: size)
                .insetBy(dx: 4.5, dy: 4.5)
            let cross = NSBezierPath()
            cross.move(to: NSPoint(x: box.minX, y: box.minY))
            cross.line(to: NSPoint(x: box.maxX, y: box.maxY))
            cross.move(to: NSPoint(x: box.maxX, y: box.minY))
            cross.line(to: NSPoint(x: box.minX, y: box.maxY))
            cross.lineWidth = 1.2
            NSColor.secondaryLabelColor.setStroke()
            cross.stroke()
        }
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: selected ? .medium : .regular),
            .foregroundColor: selected ? NSColor.labelColor : NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]
        let textFrame = NSRect(x: frame.minX + 28, y: (frame.height - 16) / 2, width: max(0, frame.width - 40), height: 16)
        (title as NSString).draw(in: textFrame, withAttributes: attributes)
    }

    // MARK: Clicking and dragging

    /// A press chooses the tab at once, as before; held and moved sideways, the tab is dragged to
    /// another place. The close box closes and is never dragged.
    override func mouseDown(with event: NSEvent) {
        endDrag()
        let point = convert(event.locationInWindow, from: nil)
        switch layout.hit(at: point, closeBoxShowingOn: closeBoxShowing) {
        case .select(let index):
            onSelect?(index)
            // Choosing it may have scrolled it into view: the grip is taken where it is now.
            guard titles.count > 1, titles.indices.contains(index) else { return }
            let grip = min(max(point.x - layout.tabFrame(index).minX, 0), layout.tabWidth)
            drag = Drag(index: index, start: point, grip: grip, pointerX: point.x, target: index)
        case .close(let index): onClose?(index)
        case .nothing: break
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard var drag else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !drag.moving && hypot(point.x - drag.start.x, point.y - drag.start.y) < Self.dragThreshold { return }
        drag.moving = true
        drag.pointerX = point.x
        self.drag = drag
        aim()
        if dragScroller == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.scrollWhileDragging() }
            RunLoop.main.add(timer, forMode: .common)
            dragScroller = timer
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag else { return }
        endDrag()
        if drag.moving, drag.target != drag.index { onMove?(drag.index, drag.target) }
    }

    /// Works out where the dragged tab would go if let go now.
    private func aim() {
        guard var drag else { return }
        drag.target = layout.dropIndex(forDraggedTabAt: drag.pointerX - drag.grip)
        self.drag = drag
        needsDisplay = true
    }

    private func scrollWhileDragging() {
        guard let drag, drag.moving else { return }
        let step = layout.dragScrollStep(pointerX: drag.pointerX)
        guard step != 0 else { return }
        scrollOffset = TabStripLayout(count: titles.count, width: bounds.width, height: bounds.height,
                                      scrollOffset: scrollOffset + step).scrollOffset
        aim()
    }

    private func endDrag() {
        dragScroller?.invalidate()
        dragScroller = nil
        if drag?.moving == true { needsDisplay = true }
        drag = nil
    }

    // MARK: Walk-through

    private func debugEvent(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent? {
        guard let window else { return nil }
        return NSEvent.mouseEvent(with: type, location: convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }

    private var debugHeldAt: NSPoint?

    /// In a walk-through: presses the middle of a tab and, with mouse events as a hand would, drags it
    /// sideways to `x` (strip coordinates) without letting go. `x` nil only presses.
    func debugPress(_ index: Int, dragTo x: CGFloat?) {
        let frame = layout.tabFrame(index)
        let start = NSPoint(x: frame.midX + 10, y: bounds.midY)
        if let down = debugEvent(.leftMouseDown, start) { mouseDown(with: down) }
        var end = start
        if let x {
            let from = layout.tabFrame(index).midX + 10
            end = NSPoint(x: x, y: bounds.midY + 2)
            for step in 1...8 {
                if let moved = debugEvent(.leftMouseDragged, NSPoint(x: from + (x - from) * CGFloat(step) / 8, y: bounds.midY + 2)) { mouseDragged(with: moved) }
            }
        }
        debugHeldAt = end
    }

    /// In a walk-through: lets go of what debugPress took.
    func debugLetGo() {
        guard let point = debugHeldAt else { return }
        debugHeldAt = nil
        if let up = debugEvent(.leftMouseUp, point) { mouseUp(with: up) }
    }

    var debugState: String {
        "scroll=\(Int(scrollOffset))/\(Int(layout.maximumScrollOffset)) dragging=\(drag?.moving == true) target=\(drag.map { String($0.target) } ?? "-")"
    }

    /// With more tabs than fit, the strip scrolls sideways.
    override func scrollWheel(with event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        scrollOffset = TabStripLayout(count: titles.count, width: bounds.width, height: bounds.height,
                                      scrollOffset: scrollOffset - delta).scrollOffset
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    private func hovered(_ event: NSEvent) -> Int? {
        switch layout.hit(at: convert(event.locationInWindow, from: nil), closeBoxShowingOn: []) {
        case .select(let index): return index
        default: return nil
        }
    }

    override func mouseMoved(with event: NSEvent) {
        hoveredIndex = hovered(event)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
    }
}
