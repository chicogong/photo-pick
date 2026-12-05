#if targetEnvironment(simulator)
import Photos
import XCTest
@testable import PhotoPick

/// Runs only on the freshly seeded simulator after ScreenTests has granted access.
@MainActor final class AlbumIntegrityTests: XCTestCase {
    private struct Snapshot: Equatable {
        let favorite: Bool
        let created: Date?
        let width: Int
        let height: Int
    }

    private func items(_ result: PHFetchResult<PHAsset>) -> [PHAsset] {
        (0..<result.count).map { result.object(at: $0) }
    }

    private func inventory() -> [String: Snapshot] {
        Dictionary(uniqueKeysWithValues: items(PHAsset.fetchAssets(with: nil)).map {
            ($0.localIdentifier, Snapshot(favorite: $0.isFavorite, created: $0.creationDate,
                                           width: $0.pixelWidth, height: $0.pixelHeight))
        })
    }

    private func waitFor(_ condition: () -> Bool, on model: LibraryModel) async throws {
        let deadline = Date().addingTimeInterval(10)
        while !condition() && model.error == nil && Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(model.error)
        XCTAssertTrue(condition())
    }

    func testExactMembershipAfterRapidMarks() async throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["PHOTOPICK_DISPOSABLE"] == "YES")
        try XCTSkipUnless(env["SIMULATOR_UDID"] == env["PHOTOPICK_TEST_UDID"] && env["SIMULATOR_UDID"] != nil)
        continueAfterFailure = false
        let model = LibraryModel()
        model.refreshAccess()
        let album = try XCTUnwrap(model.pending)
        model.select(.all)
        model.media.setVisible(true)
        let before = inventory()
        XCTAssertTrue((184...240).contains(before.count))
        func pendingIDs() -> Set<String> {
            Set(items(PHAsset.fetchAssets(in: album, options: nil)).map(\.localIdentifier))
        }
        var expected = pendingIDs()
        XCTAssertEqual(expected.count, 2)
        let targets = items(try XCTUnwrap(model.assets)).filter {
            $0.mediaType == .image && !$0.isFavorite && !expected.contains($0.localIdentifier)
        }.prefix(100)
        XCTAssertEqual(targets.count, 100)
        var elapsed: [Double] = []
        for (index, asset) in targets.enumerated() {
            let id = asset.localIdentifier
            if model.current?.localIdentifier != id {
                model.openGrid()
                XCTAssertTrue(model.jump(to: asset, in: "all"))
                model.closeGrid()
                model.media.setVisible(true)
            }
            try await waitFor({ model.canChangeMembership }, on: model)
            XCTAssertEqual(model.current?.localIdentifier, id)
            let token = model.media.generation
            let start = ProcessInfo.processInfo.systemUptime
            model.perform(.mark, token: token)
            model.perform(.mark, token: token)
            try await waitFor({ !model.busy }, on: model)
            elapsed.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            expected.insert(id)
            XCTAssertEqual(pendingIDs(), expected)
            model.perform(.mark, token: token) // delayed input for the old asset
            XCTAssertFalse(model.busy)
            if index % 10 == 0 {
                model.perform(.undo, token: model.media.generation)
                try await waitFor({ !model.busy }, on: model)
                expected.remove(id)
                XCTAssertEqual(pendingIDs(), expected)
                XCTAssertEqual(model.current?.localIdentifier, id)
                model.perform(.keep, token: model.media.generation)
            }
        }
        XCTAssertEqual(expected.count, 92)
        XCTAssertEqual(pendingIDs(), expected)
        XCTAssertEqual(inventory(), before)
        elapsed.sort()
        print("Simulator mark and readback (10ms polling): p50=\(Int(elapsed[49]))ms p95=\(Int(elapsed[94]))ms")
    }
}
#endif
