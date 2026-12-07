import XCTest
@testable import LumaCore

final class TabStripLayoutTests: XCTestCase {
    private func strip(_ count: Int, width: CGFloat, scroll: CGFloat = 0) -> TabStripLayout {
        TabStripLayout(count: count, width: width, height: 30, scrollOffset: scroll)
    }

    func testFewTabsDoNotStretchBeyondTheirMaximum() {
        let layout = strip(2, width: 1200)
        XCTAssertEqual(layout.tabWidth, TabStripLayout.maximumTabWidth)
        XCTAssertEqual(layout.maximumScrollOffset, 0)
    }

    func testTabsShareTheStripWhileTheyFit() {
        let layout = strip(8, width: 1200)
        XCTAssertEqual(layout.tabWidth, 150)
        XCTAssertEqual(layout.tabFrame(7).maxX, 1200)
    }

    /// The fault this type exists to prevent: tabs so narrow that most of each is its close box.
    func testTabsNeverShrinkBelowAReadableWidth() {
        for count in [7, 15, 40] {
            let layout = strip(count, width: 420)
            XCTAssertEqual(layout.tabWidth, TabStripLayout.minimumTabWidth)
            let closeBoxShare = TabStripLayout.closeBoxSize / layout.tabWidth
            XCTAssertLessThan(closeBoxShare, 0.2, "\(count) tabs in the narrowest window")
        }
        XCTAssertEqual(strip(15, width: 420).maximumScrollOffset, 15 * TabStripLayout.minimumTabWidth - 420)
    }

    func testScrollOffsetStaysWithinWhatThereIsToScroll() {
        XCTAssertEqual(strip(15, width: 420, scroll: -50).scrollOffset, 0)
        XCTAssertEqual(strip(15, width: 420, scroll: 99_999).scrollOffset, strip(15, width: 420).maximumScrollOffset)
        XCTAssertEqual(strip(2, width: 1200, scroll: 300).scrollOffset, 0, "nothing to scroll when everything fits")
    }

    func testClickSelectsTheTabUnderIt() {
        let layout = strip(4, width: 800)
        XCTAssertEqual(layout.hit(at: CGPoint(x: 10, y: 15), closeBoxShowingOn: []), .select(0))
        XCTAssertEqual(layout.hit(at: CGPoint(x: 799, y: 15), closeBoxShowingOn: []), .select(3))
        XCTAssertEqual(layout.hit(at: CGPoint(x: 200, y: 15), closeBoxShowingOn: []), .select(1), "a tab starts at its own left edge")
    }

    func testClickAccountsForScrolling() {
        let layout = strip(15, width: 420, scroll: 96 * 3)
        XCTAssertEqual(layout.hit(at: CGPoint(x: 5, y: 15), closeBoxShowingOn: []), .select(3))
        XCTAssertEqual(layout.tabFrame(3).minX, 0)
    }

    func testCloseBoxOnlyWorksWhereItIsShowing() {
        let layout = strip(4, width: 800)
        let onCloseBoxOfTabOne = CGPoint(x: layout.closeBox(1).midX, y: layout.closeBox(1).midY)
        XCTAssertEqual(layout.hit(at: onCloseBoxOfTabOne, closeBoxShowingOn: [1]), .close(1))
        XCTAssertEqual(layout.hit(at: onCloseBoxOfTabOne, closeBoxShowingOn: [0, 2]), .select(1), "an invisible close box must not close anything")
    }

    func testCloseBoxDoesNotReachBeyondItsOwnSquare() {
        let layout = strip(4, width: 800)
        let box = layout.closeBox(2)
        XCTAssertEqual(layout.hit(at: CGPoint(x: box.maxX + 1, y: box.midY), closeBoxShowingOn: [2]), .select(2))
        XCTAssertEqual(layout.hit(at: CGPoint(x: box.minX - 1, y: box.midY), closeBoxShowingOn: [2]), .select(2))
        XCTAssertEqual(layout.hit(at: CGPoint(x: box.midX, y: box.minY - 1), closeBoxShowingOn: [2]), .select(2))
    }

    func testClicksOutsideTheTabsDoNothing() {
        let layout = strip(2, width: 1200)
        XCTAssertEqual(layout.hit(at: CGPoint(x: 900, y: 15), closeBoxShowingOn: [0, 1]), .nothing, "empty space to the right of the last tab")
        XCTAssertEqual(layout.hit(at: CGPoint(x: -1, y: 15), closeBoxShowingOn: []), .nothing)
        XCTAssertEqual(layout.hit(at: CGPoint(x: 10, y: 31), closeBoxShowingOn: []), .nothing)
        XCTAssertEqual(strip(0, width: 800).hit(at: CGPoint(x: 10, y: 15), closeBoxShowingOn: []), .nothing)
    }

    func testRevealingATabScrollsJustEnough() {
        let layout = strip(15, width: 420)
        XCTAssertEqual(layout.scrollOffset(revealing: 0), 0)
        let toLast = layout.scrollOffset(revealing: 14)
        XCTAssertEqual(toLast, layout.maximumScrollOffset)
        let scrolled = strip(15, width: 420, scroll: toLast)
        XCTAssertEqual(scrolled.tabFrame(14).maxX, 420, accuracy: 0.001)
        XCTAssertEqual(scrolled.scrollOffset(revealing: 12), toLast, "already visible, so nothing moves")
        XCTAssertEqual(scrolled.scrollOffset(revealing: 2), 2 * TabStripLayout.minimumTabWidth)
        XCTAssertEqual(scrolled.scrollOffset(revealing: 99), toLast, "a tab that does not exist changes nothing")
    }

    // MARK: Dragging a tab

    func testADraggedTabTakesThePlaceUnderItsMiddle() {
        let layout = strip(4, width: 800)   // tabs 200 wide
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 0), 0)
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 99), 0, "not yet over half of its neighbour")
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 100), 1)
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 600), 3)
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: -500), 0, "past the left end")
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 5000), 3, "past the right end")
    }

    func testADraggedTabStaysOverTheRowOfTabs() {
        let few = strip(3, width: 1200)   // tabs 220 wide, the row ends at 660
        XCTAssertEqual(few.draggedTabX(-40), 0)
        XCTAssertEqual(few.draggedTabX(900), 440)
        XCTAssertEqual(few.dropIndex(forDraggedTabAt: 900), 2)
        let many = strip(15, width: 420, scroll: 100)
        XCTAssertEqual(many.draggedTabX(9999), 420 - TabStripLayout.minimumTabWidth, "kept inside the strip")
    }

    func testTheDropPlaceCountsWhatIsScrolledAway() {
        let layout = strip(15, width: 420, scroll: 96 * 5)
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 0), 5)
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 96 * 2 + 40), 7)
        XCTAssertEqual(layout.dropIndex(forDraggedTabAt: 96 * 2 + 50), 8)
    }

    func testHoldingADraggedTabNearAnEndScrollsThatWayOnlyWhenThereIsMore() {
        let start = strip(15, width: 420)
        XCTAssertEqual(start.dragScrollStep(pointerX: 200), 0)
        XCTAssertEqual(start.dragScrollStep(pointerX: 5), 0, "already at the left end")
        XCTAssertGreaterThan(start.dragScrollStep(pointerX: 415), 0)
        let end = strip(15, width: 420, scroll: 99_999)
        XCTAssertEqual(end.dragScrollStep(pointerX: 415), 0, "already at the right end")
        XCTAssertLessThan(end.dragScrollStep(pointerX: 5), 0)
        XCTAssertLessThan(end.dragScrollStep(pointerX: 10), 0)
        XCTAssertGreaterThan(abs(end.dragScrollStep(pointerX: -100)), abs(end.dragScrollStep(pointerX: 20)), "faster further past the end")
        XCTAssertLessThanOrEqual(abs(end.dragScrollStep(pointerX: -10_000)), 12)
        XCTAssertEqual(strip(3, width: 1200).dragScrollStep(pointerX: 1199), 0, "nothing to scroll when all fit")
    }
}
