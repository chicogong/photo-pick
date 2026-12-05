import XCTest
@testable import PhotoPickCore

final class ThumbnailTests: XCTestCase {
    func testLargeAlbumHasNoGapsOrOverlappingPages() {
        let pages = ThumbnailPages(count: 100_000)
        var next = 0
        for page in 0...pages.lastPage {
            let range = pages.range(on: page)
            XCTAssertEqual(range.lowerBound, next)
            XCTAssertLessThanOrEqual(range.count, 180)
            XCTAssertEqual(pages.page(containing: range.upperBound - 1), page)
            next = range.upperBound
        }
        XCTAssertEqual(next, 100_000)
    }

    func testEmptyAlbumAndShrinkingPage() {
        XCTAssertTrue(ThumbnailPages(count: 0).range(on: 5).isEmpty)
        let pages = ThumbnailPages(count: 181)
        XCTAssertEqual(pages.range(on: -1), 0..<180)
        XCTAssertEqual(pages.range(on: 999), 180..<181)
        XCTAssertEqual(pages.page(containing: 179), 0)
        XCTAssertEqual(pages.page(containing: 180), 1)
    }
}
