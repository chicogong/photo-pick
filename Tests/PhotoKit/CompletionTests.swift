#if targetEnvironment(simulator)
import Photos
import XCTest
@testable import PhotoPick

@MainActor final class CompletionTests: XCTestCase {
    func testAppendBackfillAndLegacyBookmark() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["PHOTOPICK_DISPOSABLE"] == "YES" && env["SIMULATOR_UDID"] != nil &&
                         env["SIMULATOR_UDID"] == env["PHOTOPICK_TEST_UDID"])
        let all = AlbumNode.all.fetchAssets()
        XCTAssertGreaterThan(all.count, 150)
        let identifiers = (0..<all.count).map { all.object(at: $0).localIdentifier }
        func fetch(_ ids: ArraySlice<String>) -> PHFetchResult<PHAsset> {
            let options = PHFetchOptions()
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            return PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: options)
        }
        let check = CompletionCheck()
        let old = fetch(identifiers[1...140])
        let last = try XCTUnwrap(old.lastObject)
        let marker = Bookmark(id: last.localIdentifier, index: 139, completed: true,
                              finishedAt: Date(), blocks: try await check.capture(old))
        XCTAssertEqual(marker.blocks?.count, 64)
        let unchanged = try await check.compare(marker, with: old)
        XCTAssertEqual(unchanged, .unchanged)
        let appended = fetch(identifiers[1...145])
        let appendResult = try await check.compare(marker, with: appended)
        XCTAssertEqual(appendResult, .appended(start: 140, count: 5))
        let backfill = try await check.compare(marker, with: fetch(identifiers[0..<140]))
        XCTAssertEqual(backfill, .changed(start: 0))
        let legacy = Bookmark(id: last.localIdentifier, index: 139, completed: true)
        let oldResult = try await check.compare(legacy, with: appended)
        XCTAssertEqual(oldResult, .legacy(after: 140))

        // Reopen a previously completed source with five or more newer items.
        let model = LibraryModel()
        model.refreshAccess()
        let videos = try XCTUnwrap(model.catalog.types.first { $0.id == "videos" })
        model.select(videos)
        let prefix = fetch(identifiers[0..<140])
        let anchor = try XCTUnwrap(prefix.lastObject)
        model.bookmarks.save(Bookmark(id: anchor.localIdentifier, index: 139, completed: true,
            finishedAt: Date(), blocks: try await check.capture(prefix)), in: "all")
        model.select(.all)
        model.media.setVisible(true)
        XCTAssertTrue(model.finished)
        let deadline = Date().addingTimeInterval(5)
        while model.endUpdate == .checking && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(model.endUpdate, .appended(start: 140, count: all.count - 140))
        model.resumeChanges()
        XCTAssertFalse(model.finished)
        XCTAssertGreaterThanOrEqual(model.position, 141)
        let resumed = try XCTUnwrap(model.current)
        model.select(videos)
        model.select(.all)
        XCTAssertEqual(model.current?.localIdentifier, resumed.localIdentifier)
        model.restart()
        XCTAssertLessThan(model.position, 141)
        XCTAssertEqual(model.undoCount, 0)
    }
}
#endif
