import Foundation
import XCTest
@testable import PhotoPickCore

final class BrowsingTests: XCTestCase {
    func testFourArrowsAreReadOnly() {
        XCTAssertEqual(ReviewAction.arrow(keyCode: 123), .previous)
        XCTAssertEqual(ReviewAction.arrow(keyCode: 126), .previous)
        XCTAssertEqual(ReviewAction.arrow(keyCode: 124), .next)
        XCTAssertEqual(ReviewAction.arrow(keyCode: 125), .next)
        XCTAssertNil(ReviewAction.arrow(keyCode: 51))
    }

    func testSwipeCannotRepeatOrCrossAssets() {
        let id = UUID()
        var swipe = PageGesture()
        swipe.begin(id)
        XCTAssertNil(swipe.move(dx: -40, dy: 10, generation: id))
        XCTAssertEqual(swipe.move(dx: -15, dy: -1, generation: id), .next)
        XCTAssertNil(swipe.move(dx: -200, dy: 0, generation: id))
        swipe.begin(id)
        XCTAssertNil(swipe.move(dx: 80, dy: 0, generation: UUID()))
        swipe.begin(id)
        XCTAssertNil(swipe.move(dx: 3, dy: 110, generation: id))
        XCTAssertEqual(swipe.end(generation: id), .grid)
        XCTAssertNil(swipe.end(generation: id))
        swipe.begin(id)
        XCTAssertNil(swipe.move(dx: 0, dy: 75, generation: id))
        XCTAssertNil(swipe.move(dx: 0, dy: -40, generation: id))
        XCTAssertNil(swipe.end(generation: id))
        swipe.begin(id)
        XCTAssertNil(swipe.move(dx: 0, dy: 80, generation: id))
        XCTAssertNil(swipe.end(generation: UUID()))
        swipe.begin(id)
        XCTAssertNil(swipe.move(dx: 0, dy: -100, generation: id))
        XCTAssertNil(swipe.move(dx: 200, dy: 0, generation: id))
        XCTAssertNil(ReviewAction.horizontalSwipe(x: -150, y: -145))
        XCTAssertEqual(ReviewAction.horizontalSwipe(x: 90, y: 3), .previous)
    }

    func testWheelBurstAndPhysicalDirection() {
        var wheel = WheelTurn()
        XCTAssertEqual(wheel.turn(down: 1, time: 1), .next)
        XCTAssertNil(wheel.turn(down: 20, time: 1.05))
        XCTAssertEqual(wheel.turn(down: -4, time: 1.2), .previous)
    }

    func testClickRequiresSamePhotoAtBothEndsAndNoDrag() {
        let id = UUID()
        func click(_ end: UUID, down: Bool = true, up: Bool = true, right: Bool = false,
                   dragged: Bool = false, dx: Double = 0, seconds: Double = 0.1) -> ReviewAction? {
            ReviewPress(token: id, secondary: right, canMark: down, start: 0, dragged: dragged)
                .release(on: end, secondary: right, canMark: up, time: seconds, dx: dx, dy: 0)
        }
        XCTAssertEqual(click(id), .mark)
        XCTAssertEqual(click(id, down: false, up: false, right: true), .next)
        XCTAssertNil(click(UUID()))
        XCTAssertNil(click(id, down: false))
        XCTAssertNil(click(id, up: false))
        XCTAssertNil(click(id, dragged: true))
        XCTAssertNil(click(id, seconds: 1))
        XCTAssertNil(click(id, dx: 7))
        XCTAssertEqual(click(id, dx: 70), .previous)
    }

    func testDedicatedAlbumsCannotBeInterchanged() {
        for role in [ManagedAlbum.pending, .temporary] {
            for name in [ManagedAlbum.pending.title, ManagedAlbum.temporary.title] {
                XCTAssertEqual(role.accepts(title: name, regular: true, editable: true, id: "a", boundID: "a"),
                               name == role.title)
                XCTAssertFalse(role.accepts(title: name, regular: true, editable: true, id: "b", boundID: "a"))
            }
        }
    }

    func testCompletionBookmarkReadsPreviousFormatAndPersistsSnapshot() throws {
        let old = Data(#"{"id":"last","index":130,"completed":true}"#.utf8)
        let decoded = try JSONDecoder().decode(Bookmark.self, from: old)
        XCTAssertTrue(decoded.completed)
        XCTAssertNil(decoded.blocks)
        let complete = Bookmark(id: "last", index: 130, completed: true, finishedAt: Date(),
                                blocks: Data(repeating: 0x7f, count: 64))
        XCTAssertEqual(try JSONDecoder().decode(Bookmark.self, from: JSONEncoder().encode(complete)), complete)
    }

    func testIndependentSourcesSurviveReopeningAndUpgrade() {
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("old", forKey: "cursor.source")
        let store = Bookmarks(defaults: defaults)
        XCTAssertEqual(store["source"]?.id, "old")
        let saved = Bookmark(id: "item", index: 75, completed: false)
        store.save(saved, in: "source")
        store.save(Bookmark(id: "other", index: 3, completed: true), in: "pending")
        XCTAssertEqual(store["source"], saved)
        let reopened = Bookmarks(defaults: defaults)
        XCTAssertEqual(reopened["source"], saved)
        XCTAssertEqual(reopened["pending"]?.completed, true)
        XCTAssertNil(reopened["unknown"])
    }

    func testDecodesUnderlyingPlaybackErrorWithoutAssumingICloud() {
        let denied = NSError(domain: NSPOSIXErrorDomain, code: 1)
        let player = NSError(domain: "AVFoundationErrorDomain", code: -11800,
                             userInfo: [NSUnderlyingErrorKey: denied])
        XCTAssertEqual(VideoFailure.reason(player), .access)
        XCTAssertEqual(VideoFailure.reason(nil), .playback)
        XCTAssertEqual(VideoFailure.reason(nil, inCloud: true), .cloud)
        XCTAssertEqual(VideoFailure.reason(URLError(.notConnectedToInternet)), .network)
    }

    func testRetryOnlyOnceAndInvalidateOldPlayer() {
        var attempt = VideoAttempt()
        let first = attempt.id
        XCTAssertFalse(attempt.retry(after: .cancelled))
        XCTAssertFalse(attempt.retry(after: .access))
        XCTAssertEqual(first, attempt.id)
        XCTAssertTrue(attempt.retry(after: .network))
        XCTAssertNotEqual(first, attempt.id)
        XCTAssertFalse(attempt.retry(after: .playback))
    }
}
