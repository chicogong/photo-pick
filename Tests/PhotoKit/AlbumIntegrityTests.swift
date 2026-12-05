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
            try await Task.sleep(for: .milliseconds(1))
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
        let temporary = try XCTUnwrap(model.temporary)
        func savedIDs() -> Set<String> {
            Set(items(PHAsset.fetchAssets(in: temporary, options: nil)).map(\.localIdentifier))
        }
        XCTAssertTrue(savedIDs().isEmpty)
        var elapsed: [Double] = []
        var gaps: [Double] = []
        let heartbeat = Task { @MainActor in
            var previous = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2))
                let now = ProcessInfo.processInfo.systemUptime
                gaps.append((now - previous) * 1000)
                previous = now
            }
        }
        defer { heartbeat.cancel() }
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
            if index == 0 {
                let initial = model.media.generation
                model.toggleTemporary(token: initial)
                model.toggleTemporary(token: initial)
                try await waitFor({ !model.busy }, on: model)
                XCTAssertEqual(savedIDs(), [id])
                XCTAssertEqual(pendingIDs(), expected)
                XCTAssertEqual(model.current?.localIdentifier, id)
                model.perform(.mark, token: model.media.generation)
                XCTAssertFalse(model.busy)
                model.toggleTemporary(token: model.media.generation)
                try await waitFor({ !model.busy }, on: model)
                XCTAssertTrue(savedIDs().isEmpty)
                // No yield between displaying the cached thumbnail and issuing the mark.
                let tile = ThumbnailPreview()
                tile.load(asset)
                try await waitFor({ tile.image != nil }, on: model)
                model.openGrid()
                model.closeGrid(from: tile)
                model.media.setVisible(true)
                XCTAssertFalse(model.media.ready)
                XCTAssertTrue(model.canChangeMembership)
                XCTAssertFalse(model.media.canReview(targets[targets.startIndex + 1]))
                model.toggleTemporary(token: initial)
                XCTAssertFalse(model.busy)
            }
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
        heartbeat.cancel()
        await heartbeat.value
        gaps.sort()
        if !gaps.isEmpty {
            print("Main actor 2ms probe, full mark loop: p95=\(gaps[95 * (gaps.count - 1) / 100])ms max=\(gaps.last!)ms samples=\(gaps.count)")
        }
        XCTAssertEqual(expected.count, 92)
        XCTAssertEqual(pendingIDs(), expected)
        XCTAssertTrue(savedIDs().isEmpty)
        XCTAssertEqual(inventory(), before)
        // The last 20 decisions include two keeps. Undo each by asset identity.
        XCTAssertEqual(model.undoCount, 20)
        for index in (80..<100).reversed() {
            let asset = targets[index]
            model.perform(.undo, token: model.media.generation)
            try await waitFor({ !model.busy }, on: model)
            XCTAssertEqual(model.undoCount, index - 80)
            XCTAssertEqual(model.current?.localIdentifier, asset.localIdentifier)
            expected.remove(asset.localIdentifier)
            XCTAssertEqual(pendingIDs(), expected)
        }
        model.perform(.undo, token: model.media.generation)
        XCTAssertFalse(model.busy)
        for index in 80..<100 {
            let asset = targets[index]
            model.openGrid()
            XCTAssertTrue(model.jump(to: asset, in: "all"))
            model.closeGrid()
            model.media.setVisible(true)
            try await waitFor({ model.canChangeMembership }, on: model)
            if index % 10 == 0 { model.perform(.keep, token: model.media.generation) }
            else {
                model.perform(.mark, token: model.media.generation)
                try await waitFor({ !model.busy }, on: model)
                expected.insert(asset.localIdentifier)
            }
        }
        XCTAssertEqual(pendingIDs(), expected)
        // A pending batch is all-or-nothing when a selected reference is stale.
        model.openPending()
        let pend = try XCTUnwrap(model.assets)
        let restored = [pend.object(at: 2), pend.object(at: 87)]
        let keys = Set(restored.map(PreviewKey.init))
        let outside = try XCTUnwrap(targets.first { !expected.contains($0.localIdentifier) })
        let source = album.localIdentifier
        let generation = model.media.generation
        model.restoreBatch(keys, source: "all", token: generation)
        XCTAssertFalse(model.busy)
        model.restoreBatch(keys, source: source, token: UUID())
        XCTAssertFalse(model.busy)
        model.restoreBatch(keys.union([PreviewKey(outside)]), source: source, token: generation)
        for _ in 0..<200 where model.busy { try await Task.sleep(for: .milliseconds(1)) }
        XCTAssertNotNil(model.error)
        XCTAssertEqual(pendingIDs(), expected)
        model.error = nil
        model.restoreBatch(keys, source: source, token: model.media.generation)
        try await waitFor({ !model.busy }, on: model)
        expected.subtract(restored.map(\.localIdentifier))
        XCTAssertEqual(pendingIDs(), expected)
        XCTAssertEqual(inventory(), before)
        XCTAssertTrue(savedIDs().isEmpty)
        #if compiler(>=6.4)
        if #available(iOS 27, *) {
            let details = AssetDetails.read(restored[0])
            XCTAssertNotNil(details.filename)
            XCTAssertNotNil(details.size)
        }
        #endif
        elapsed.sort()
        print("Simulator mark and readback (1ms polling): p50=\(Int(elapsed[49]))ms p95=\(Int(elapsed[94]))ms")
    }
}
#endif
