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
        swipe.move(dx: -40, dy: 10)
        swipe.move(dx: -40, dy: -1)
        XCTAssertEqual(swipe.finish(id), .next)
        XCTAssertNil(swipe.finish(id))
        swipe.begin(id)
        swipe.move(dx: 80, dy: 0)
        XCTAssertNil(swipe.finish(UUID()))
        XCTAssertNil(ReviewAction.horizontalSwipe(x: -150, y: -145))
        XCTAssertEqual(ReviewAction.horizontalSwipe(x: 90, y: 3), .previous)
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
