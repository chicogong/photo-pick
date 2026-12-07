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

    private(set) var cancelled: [PHImageRequestID] = []
    override func cancelImageRequest(_ requestID: PHImageRequestID) { cancelled.append(requestID) }
}

@MainActor final class PreviewLoadingTests: XCTestCase {
    func testWiFiLookAheadCancellationAndReuse() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["PHOTOPICK_DISPOSABLE"] == "YES" && env["SIMULATOR_UDID"] != nil &&
                          env["SIMULATOR_UDID"] == env["PHOTOPICK_TEST_UDID"])
        continueAfterFailure = false
        let assets = PHAsset.fetchAssets(with: .image, options: nil)
        let first = assets.object(at: 0), second = assets.object(at: 1)
        let local = RecordingImageManager(), cloud = RecordingImageManager()
        let a = ThumbnailPreview(manager: local), b = ThumbnailPreview(manager: local)
        a.load(first)
        b.load(second)
        let loader = PhoneLookAhead(manager: cloud, observeNetwork: false)
        loader.select(first, preview: a)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(cloud.requests.isEmpty)
        loader.setAllowed(true)
        loader.select(second, preview: b)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(cloud.requests.count, 1)
        XCTAssertEqual(cloud.requests[0].id, second.localIdentifier)
        XCTAssertTrue(cloud.requests[0].network)
        loader.setAllowed(false)
        XCTAssertEqual(cloud.cancelled, [1])
        let sample = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { _ in }
        cloud.requests[0].deliver(sample, nil)
        await Task.yield()
        XCTAssertNil(b.image)
        loader.setAllowed(true)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(cloud.requests.count, 2)
        cloud.requests[1].deliver(sample, nil)
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertTrue(b.image === sample)
        let media = MediaController(cache: local)
        media.load(second, from: b)
        XCTAssertTrue(media.canReview(second))
        XCTAssertFalse(media.canReview(first))
        loader.select(first, preview: a)
        loader.clear()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(cloud.requests.count, 2)
        media.clear()
    }

    func testThousandWarmPreviewSwitches() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["PHOTOPICK_DISPOSABLE"] == "YES" && env["SIMULATOR_UDID"] != nil &&
                          env["SIMULATOR_UDID"] == env["PHOTOPICK_TEST_UDID"])
        continueAfterFailure = false
        let assets = PHAsset.fetchAssets(with: .image, options: nil)
        let pair = [assets.object(at: 0), assets.object(at: 1)]
        let tiles = [ThumbnailPreview(), ThumbnailPreview()]
        for i in pair.indices { tiles[i].load(pair[i]) }
        let deadline = Date().addingTimeInterval(10)
        while tiles.contains(where: { $0.image == nil }) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(tiles.allSatisfy { $0.image != nil })
        let media = MediaController()
        media.setVisible(true)
        var delays: [Double] = [], footprints: [Int] = []
        for turn in 0..<1000 {
            let i = turn % 2
            let begin = ProcessInfo.processInfo.systemUptime
            media.load(pair[i], from: tiles[i])
            media.neighbors(of: pair[i], before: i == 1 ? pair[0] : nil, after: i == 0 ? pair[1] : nil)
            XCTAssertTrue(media.canReview(pair[i]))
            delays.append((ProcessInfo.processInfo.systemUptime - begin) * 1000)
            try await Task.sleep(for: .milliseconds(3))
            if (turn + 1) % 200 == 0 { footprints.append(try footprintMiB()) }
        }
        media.clear()
        print("1,000 warm preview switches: ready p95=\(delays.sorted()[949])ms; footprint MiB every 200=\(footprints)")
        XCTAssertLessThan(delays.sorted()[949], 100)
    }

    private func footprintMiB() throws -> Int {
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        XCTAssertEqual(status, KERN_SUCCESS)
        return Int(info.phys_footprint / 1_048_576)
    }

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
