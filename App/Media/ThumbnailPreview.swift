import Photos
import SwiftUI

/// Each visible cell owns a cancellable local request, independent of SwiftUI view snapshots.
@MainActor final class ThumbnailPreview: ObservableObject {
    @Published private(set) var image: PlatformImage?
    @Published private(set) var cloud = false
    private var request: PHImageRequestID?
    private var ticket: UUID?
    private var final = false

    func load(_ asset: PHAsset) {
        guard ticket == nil else { return }
        let token = UUID()
        ticket = token
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast
        options.deliveryMode = .opportunistic
        request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 256, height: 256),
            contentMode: .aspectFill, options: options) { [weak self] result, info in
            let remote = info?[PHImageResultIsInCloudKey] as? Bool == true
            let draft = info?[PHImageResultIsDegradedKey] as? Bool == true
            Task { @MainActor in
                guard let self, self.ticket == token, !self.final else { return }
                if let result {
                    self.image = result
                    self.final = !draft
                }
                self.cloud = remote
            }
        }
    }

    func cancel() {
        ticket = nil
        if let request { PHImageManager.default().cancelImageRequest(request) }
        request = nil
        image = nil
        cloud = false
        final = false
    }
}
