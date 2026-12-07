import XCTest
@testable import PhotoPickCore
final class ReviewTests: XCTestCase {
    func testUnloadedCannotMark() { var g = ReviewGate(); g.show("a"); XCTAssertNil(g.begin()) }
    func testStaleCallback() { var g = ReviewGate(); g.show("a"); g.show("b"); g.loaded("a"); XCTAssertNil(g.begin()); g.loaded("b"); XCTAssertEqual(g.begin(), "b") }
    func testRepeatedInputCannotMarkTwice() { var g = ReviewGate(); g.show("a"); g.loaded("a"); XCTAssertEqual(g.begin(), "a"); XCTAssertNil(g.begin()); g.finish("wrong"); XCTAssertNil(g.begin()); g.finish("a"); XCTAssertEqual(g.begin(), "a") }
    func testNewAssetRequiresNewLoad() { var g = ReviewGate(); g.show("a"); g.loaded("a"); _ = g.begin(); g.show("b"); g.finish("a"); XCTAssertNil(g.begin()) }
    func testFnTap() { var f = FnTap(); f.down(at: 1, otherModifiers: false); XCTAssertTrue(f.up(at: 1.1, otherModifiers: false)); XCTAssertFalse(f.up(at: 1.2, otherModifiers: false)) }
    func testFnChordAndLongPress() { var f = FnTap(); f.down(at: 1, otherModifiers: false); f.cancel(); XCTAssertFalse(f.up(at: 1.1, otherModifiers: false)); f.down(at: 2, otherModifiers: false); XCTAssertFalse(f.up(at: 3, otherModifiers: false)); f.down(at: 4, otherModifiers: true); XCTAssertFalse(f.up(at: 4.1, otherModifiers: false)) }
    func testLargeLazyCursor() { var visits = 0; let n = ReviewCursor.next(count: 100_000, startingAt: 90_000) { i in visits += 1; return i == 90_003 }; XCTAssertEqual(n, 90_003); XCTAssertEqual(visits, 4) }
    func testCursorBoundaries() { XCTAssertNil(ReviewCursor.next(count: 0, startingAt: 0) { _ in true }); XCTAssertNil(ReviewCursor.next(count: 10, startingAt: 10) { _ in true }); XCTAssertEqual(ReviewCursor.next(count: 10, startingAt: 9, step: -1) { $0 == 3 }, 3); XCTAssertNil(ReviewCursor.next(count: 10, startingAt: 0, step: 0) { _ in true }) }
}

extension ReviewTests {
    func testOnlyExactBoundOrdinaryAlbumIsWritable() {
        func valid(_ name: String?, _ id: String = "bound", _ regular: Bool = true, _ editable: Bool = true) -> Bool {
            ManagedAlbum.pending.accepts(title: name, regular: regular, editable: editable, id: id, boundID: "bound")
        }
        let title = ManagedAlbum.pending.title
        XCTAssertTrue(valid(title))
        XCTAssertFalse(valid(nil))
        XCTAssertFalse(valid("待删除"))
        XCTAssertFalse(valid(title + " "))
        XCTAssertFalse(valid(title, "replacement"))
        XCTAssertFalse(valid(title, "bound", false))
        XCTAssertFalse(valid(title, "bound", true, false))
    }

    func testSwipeDirectionsAndAmbiguity() {
        XCTAssertEqual(ReviewAction.swipe(x: 12, y: -90), .mark)
        XCTAssertEqual(ReviewAction.swipe(x: -80, y: -8), .keep)
        XCTAssertEqual(ReviewAction.swipe(x: 0, y: 100), .grid)
        XCTAssertNil(ReviewAction.swipe(x: -100, y: -110))
        XCTAssertNil(ReviewAction.swipe(x: 5, y: -84))
        XCTAssertNil(ReviewAction.swipe(x: 5, y: 55))
        XCTAssertEqual(ReviewAction.swipe(x: 5, y: 60), .grid)
    }

    func testShortUpwardMarkCanPauseAndRetract() {
        var pull = MarkPull(distance: 34)
        pull.update(up: 23, across: 1, upwardSpeed: 1200)
        XCTAssertFalse(pull.armed)
        pull.update(up: 24, across: 2, upwardSpeed: 550)
        XCTAssertTrue(pull.armed)
        pull.update(up: 24, across: 2, upwardSpeed: 0)
        XCTAssertTrue(pull.armed)
        pull.update(up: 12, across: 0, upwardSpeed: -400)
        XCTAssertFalse(pull.armed)
        pull.update(up: 33, across: 0, upwardSpeed: 0)
        XCTAssertFalse(pull.armed)
        pull.update(up: 34, across: 0, upwardSpeed: 0)
        XCTAssertTrue(pull.armed)
        pull.update(up: 34, across: 39, upwardSpeed: 900)
        XCTAssertFalse(pull.armed)
    }

    func testConfigurableUpwardTravel() {
        XCTAssertEqual(MarkPull().distance, 16)
        XCTAssertEqual(MarkPull(distance: .nan).distance, 16)
        XCTAssertEqual(MarkPull(distance: -1).distance, 8)
        XCTAssertEqual(MarkPull(distance: 900).distance, 72)
        for threshold in [8.0, 16, 28, 72] {
            var pull = MarkPull(distance: threshold)
            pull.update(up: threshold - 1, across: 0, upwardSpeed: 30)
            XCTAssertFalse(pull.armed)
            pull.update(up: threshold, across: 0, upwardSpeed: 0)
            XCTAssertTrue(pull.armed)
            pull.update(up: 2, across: 0, upwardSpeed: 0)
            XCTAssertFalse(pull.armed)
        }
    }

    func testBookmarkFollowsIdentityAndHandlesMissingAnchor() {
        let bookmark = Bookmark(id: "a", index: 20, completed: false)
        XCTAssertEqual(bookmark.start(resolved: 30, count: 40), 30)
        XCTAssertEqual(bookmark.start(resolved: nil, count: 6), 5)
        XCTAssertEqual(bookmark.start(resolved: nil, count: 0), 0)
    }

    func testCompletionSurvivesReopenAndAllowsAppendedItems() {
        let bookmark = Bookmark(id: "a", index: 4, completed: true)
        XCTAssertEqual(bookmark.start(resolved: 4, count: 5), 5)
        XCTAssertEqual(bookmark.start(resolved: 4, count: 6), 5)
        XCTAssertEqual(bookmark.start(resolved: nil, count: 6), 4)
    }
}
