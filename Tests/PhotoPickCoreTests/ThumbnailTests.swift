import Foundation
import XCTest
@testable import PhotoPickCore

final class ThumbnailTests: XCTestCase {
    func testLargeGridHasNoGapsAfterResize() {
        for columns in [3, 5, 11, 27] {
            let rows = GridRows(count: 100_000, columns: columns)
            var next = 0
            for row in 0..<rows.rowCount {
                let range = rows.indices(in: row)
                XCTAssertEqual(range.lowerBound, next)
                XCTAssertLessThanOrEqual(range.count, columns)
                XCTAssertEqual(rows.row(containing: range.upperBound - 1), row)
                next = range.upperBound
            }
            XCTAssertEqual(next, 100_000)
        }
    }

    func testEmptyAlbumAndShrinkingGrid() {
        XCTAssertEqual(GridRows(count: 0, columns: 0).rowCount, 0)
        let rows = GridRows(count: 181, columns: 4)
        XCTAssertEqual(rows.row(containing: -1), 0)
        XCTAssertEqual(rows.row(containing: 999), 45)
        XCTAssertEqual(rows.indices(in: 45), 180..<181)
        XCTAssertTrue(rows.indices(in: 46).isEmpty)
    }

    func testPreviewRegionsNeverOverlap() {
        for width in [320.0, 390, 545, 560, 820, 1200, 3200] {
            for height in [190.0, 720, 1440] {
                let size = CGSize(width: width, height: height)
                let layout = PreviewLayout(size: size, previews: true)
                XCTAssertLessThanOrEqual(layout.previewWidth * 2, width)
                XCTAssertLessThanOrEqual(layout.side * 2, width * 0.41)
                XCTAssertLessThanOrEqual(layout.previewHeight, height)
                if layout.strip > 0 { XCTAssertEqual(layout.side, 0) }
                let zoomed = PreviewLayout(size: size, previews: false)
                XCTAssertEqual(zoomed.strip + zoomed.side, 0)
            }
        }
    }
}
