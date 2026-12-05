#if targetEnvironment(simulator)
import Photos
import UIKit
import XCTest
@testable import PhotoPick

private final class RecordingImageManager: PHCachingImageManager {
    struct Request {
        let id: String
        let network: Bool
        let deliver: (UIImage?, [AnyHashable: Any]?) -> Void
    }

    private(set) var requests: [Request] = []

    override func requestImage(for asset: PHAsset, targetSize: CGSize, contentMode: PHImageContentMode,
                               options: PHImageRequestOptions?,
                               resultHandler: @escaping (UIImage?, [AnyHashable: Any]?) -> Void) -> PHImageRequestID {
        requests.append(Request(id: asset.localIdentifier, network: options?.isNetworkAccessAllowed == true,
                                deliver: resultHandler))
        return PHImageRequestID(requests.count)
    }

    override func cancelImageRequest(_ requestID: PHImageRequestID) {}
}

@MainActor final class PreviewLoadingTests: XCTestCase {
    func testRapidReviewAndCloudFallback() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["PHOTOPICK_DISPOSABLE"] == "YES" && env["SIMULATOR_UDID"] != nil &&
                          env["SIMULATOR_UDID"] == env["PHOTOPICK_TEST_UDID"])
        continueAfterFailure = false
        let result = PHAsset.fetchAssets(with: .image, options: nil)
        XCTAssertGreaterThanOrEqual(result.count, 2)
        let pair = [result.object(at: 0), result.object(at: 1)]
        let tiles = [ThumbnailPreview(), ThumbnailPreview()]
        for i in pair.indices { tiles[i].load(pair[i]) }
        let deadline = Date().addingTimeInterval(10)
        while tiles.contains(where: { $0.image == nil }) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(tiles.allSatisfy { $0.image != nil })
        let manager = RecordingImageManager()
        let media = MediaController(cache: manager)
        media.setVisible(true)
        for i in 0..<100 {
            let n = i % 2
            media.load(pair[n], from: tiles[n])
            XCTAssertTrue(media.canReview(pair[n]))
            XCTAssertFalse(media.canReview(pair[1 - n]))
            try await Task.sleep(for: .milliseconds(40))
        }
        try await Task.sleep(for: .milliseconds(150))
        print("100 cached photo switches at 40ms intervals: detail requests=\(manager.requests.count)")
        XCTAssertEqual(manager.requests.count, 1)
        XCTAssertFalse(manager.requests[0].network)
        XCTAssertEqual(manager.requests[0].id, pair[1].localIdentifier)
        // A local-only miss while hidden is retried only when the same item returns.
        media.setVisible(false)
        manager.requests[0].deliver(nil, [PHImageResultIsInCloudKey: true])
        try await Task.sleep(for: .milliseconds(180))
        XCTAssertEqual(manager.requests.count, 1)
        media.setVisible(true)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(manager.requests.count, 2)
        XCTAssertTrue(manager.requests[1].network)
        media.load(pair[0], from: tiles[0])
        manager.requests[1].deliver(tiles[1].image, nil)
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertFalse(media.ready)
        XCTAssertTrue(media.image === tiles[0].image)
        // A local final cancels the fallback scheduled by a degraded response.
        let local = try XCTUnwrap(manager.requests.last)
        XCTAssertFalse(local.network)
        local.deliver(tiles[0].image, [PHImageResultIsDegradedKey: true])
        local.deliver(tiles[0].image, nil)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(media.ready)
        XCTAssertEqual(manager.requests.count, 3)
        media.clear()
        tiles.forEach { $0.cancel() }
    }
}
#endif
