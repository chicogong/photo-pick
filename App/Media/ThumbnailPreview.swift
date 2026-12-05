import Photos
import SwiftUI

struct PreviewKey: Hashable {
    let identifier: String
    let revision: Date?

    init(_ asset: PHAsset) {
        identifier = asset.localIdentifier
        revision = asset.modificationDate
    }
}

/// A small, uncropped local preview. Only the grid view crops it to a square.
@MainActor final class ThumbnailPreview: ObservableObject {
    @Published private(set) var image: PlatformImage?
    @Published private(set) var cloud = false
    private(set) var key: PreviewKey?
    private var request: PHImageRequestID?
    private var ticket: UUID?
    private var final = false

    func load(_ asset: PHAsset, size: CGFloat = 256,
              received: ((PreviewKey, PlatformImage) -> Void)? = nil) {
        guard ticket == nil else { return }
        let token = UUID()
        let identity = PreviewKey(asset)
        ticket = token
        key = identity
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast
        options.deliveryMode = .opportunistic
        request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: size, height: size),
            contentMode: .aspectFit, options: options) { [weak self] result, info in
            let remote = info?[PHImageResultIsInCloudKey] as? Bool == true
            let draft = info?[PHImageResultIsDegradedKey] as? Bool == true
            let valid = info?[PHImageErrorKey] == nil && info?[PHImageCancelledKey] as? Bool != true
            Task { @MainActor in
                guard let self, self.ticket == token, !self.final else { return }
                if let result, valid, result.size.width > 0, result.size.height > 0 {
                    self.image = result
                    self.final = !draft
                    received?(identity, result)
                }
                self.cloud = remote
            }
        }
    }

    func cancel() {
        ticket = nil
        if let request { PHImageManager.default().cancelImageRequest(request) }
        request = nil
        key = nil
        image = nil
        cloud = false
        final = false
    }
}
