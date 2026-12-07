#if os(iOS)
import Network
import Photos
import UIKit

/// One speculative display preview, only while the foreground item is ready.
@MainActor final class PhoneLookAhead {
    private let manager: PHImageManager
    private var monitor: NWPathMonitor?
    private var allowed = false
    private var asset: PHAsset?
    private weak var tile: ThumbnailPreview?
    private var ticket: UUID?
    private var request: PHImageRequestID?
    private var delay: Task<Void, Never>?

    init(manager: PHImageManager, observeNetwork: Bool = true) {
        self.manager = manager
        guard observeNetwork else { return }
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied && path.usesInterfaceType(.wifi)
                && !path.isConstrained && !path.isExpensive
            Task { @MainActor in self?.setAllowed(available) }
        }
        monitor.start(queue: DispatchQueue(label: "PhotoPick.WiFi"))
    }

    deinit {
        monitor?.cancel()
        delay?.cancel()
        if let request { manager.cancelImageRequest(request) }
    }

    func setAllowed(_ value: Bool) {
        guard value != allowed else { return }
        allowed = value
        if value { schedule() } else { cancelRequest() }
    }

    func select(_ candidate: PHAsset?, preview: ThumbnailPreview?) {
        guard let candidate, candidate.mediaType == .image || candidate.mediaType == .video, let preview,
              preview.key == PreviewKey(candidate) else { clear(); return }
        guard tile !== preview else { return }
        clear()
        asset = candidate
        tile = preview
        schedule()
    }

    func clear() {
        cancelRequest()
        asset = nil
        tile = nil
    }

    private func cancelRequest() {
        ticket = nil
        delay?.cancel()
        delay = nil
        if let request { manager.cancelImageRequest(request) }
        request = nil
    }

    private func schedule() {
        guard allowed, ticket == nil, let asset, let tile else { return }
        let key = PreviewKey(asset)
        let token = UUID()
        ticket = token
        delay = Task { [weak self, weak tile] in
            try? await Task.sleep(for: .milliseconds(240))
            guard !Task.isCancelled, let self, ticket == token, let tile, tile.key == key,
                  tile.image == nil || tile.cloud else { return }
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.resizeMode = .fast
            options.deliveryMode = .opportunistic
            request = manager.requestImage(for: asset, targetSize: CGSize(width: 1280, height: 1280),
                contentMode: .aspectFit, options: options) { [weak self, weak tile] image, info in
                let degraded = info?[PHImageResultIsDegradedKey] as? Bool == true
                let valid = info?[PHImageErrorKey] == nil && info?[PHImageCancelledKey] as? Bool != true
                Task { @MainActor in
                    guard let self, self.ticket == token else { return }
                    if !degraded { self.request = nil }
                    guard valid, let image, image.size.width > 0, image.size.height > 0 else { return }
                    tile?.acceptPrefetch(image, for: key, final: !degraded)
                }
            }
        }
    }
}
#endif
