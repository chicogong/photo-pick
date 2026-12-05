import CryptoKit
import Photos

enum EndUpdate: Equatable {
    case unchanged, checking
    case legacy(after: Int?)
    case appended(start: Int, count: Int)
    case changed(start: Int)

    var start: Int? {
        switch self {
        case .appended(let index, _), .changed(let index): return index
        case .legacy(let after): return after
        default: return nil
        }
    }
}

/// Store one SHA-256 per 128 ordered IDs and modification dates at the end of
/// a pass. A comparison reads metadata in bounded batches on this actor.
actor CompletionCheck {
    private let group = 128

    func capture(_ assets: PHFetchResult<PHAsset>) throws -> Data {
        var result = Data()
        for first in stride(from: 0, to: assets.count, by: group) {
            try Task.checkCancellation()
            result.append(digest(assets, first..<min(first + group, assets.count)))
        }
        return result
    }

    func compare(_ old: Bookmark, with assets: PHFetchResult<PHAsset>) throws -> EndUpdate {
        let previousCount = old.index + 1
        guard previousCount > 0, let blocks = old.blocks,
              blocks.count == ((previousCount - 1) / group + 1) * 32 else {
            let anchor = PHAsset.fetchAssets(withLocalIdentifiers: [old.id], options: nil).firstObject
            let index = anchor.map { assets.index(of: $0) } ?? NSNotFound
            return .legacy(after: index != NSNotFound && index < assets.count - 1 ? index + 1 : nil)
        }
        let common = min(previousCount, assets.count)
        for first in stride(from: 0, to: common, by: group) {
            try Task.checkCancellation()
            let offset = first / group * 32
            if digest(assets, first..<min(first + group, common)) != blocks[offset..<(offset + 32)] {
                return .changed(start: first)
            }
        }
        if assets.count > previousCount {
            return .appended(start: previousCount, count: assets.count - previousCount)
        }
        return .unchanged
    }

    private func digest(_ assets: PHFetchResult<PHAsset>, _ range: Range<Int>) -> Data {
        autoreleasepool {
            var bytes = Data()
            for index in range {
                let item = assets.object(at: index)
                bytes.append(contentsOf: item.localIdentifier.utf8)
                bytes.append(0)
                var revision = (item.modificationDate?.timeIntervalSinceReferenceDate.bitPattern ?? UInt64.max).littleEndian
                withUnsafeBytes(of: &revision) { bytes.append(contentsOf: $0) }
            }
            return Data(SHA256.hash(data: bytes))
        }
    }
}
