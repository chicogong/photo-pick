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
