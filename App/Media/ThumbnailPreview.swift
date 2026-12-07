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
    private let manager: PHImageManager

    init(manager: PHImageManager = .default()) { self.manager = manager }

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
        request = manager.requestImage(for: asset, targetSize: CGSize(width: size, height: size),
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

    #if os(iOS)
    func acceptPrefetch(_ result: UIImage, for identity: PreviewKey, final: Bool) {
        guard key == identity else { return }
        if final || image == nil { image = result }
        if final { self.final = true; cloud = false }
    }
    #endif

    func cancel() {
        ticket = nil
        if let request { manager.cancelImageRequest(request) }
        request = nil
        key = nil
        image = nil
        cloud = false
        final = false
    }
}
