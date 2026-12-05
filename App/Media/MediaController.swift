import SwiftUI
import Photos
import AVFoundation
#if os(macOS)
typealias PlatformImage = NSImage
#else
typealias PlatformImage = UIImage
#endif

@MainActor final class MediaController: ObservableObject {
    @Published private(set) var generation = UUID()
    @Published private(set) var image: PlatformImage?
    @Published private(set) var player: AVPlayer?
    @Published private(set) var ready = false
    @Published private(set) var failure: String?
    @Published private(set) var video = VideoAttempt()
    @Published private(set) var percent: Int?
    @Published private(set) var slow = false
    private var timer: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var videoAsset: PHAsset?
    private var waitingToRetry = false
    var failed: Bool { failure != nil }
    @Published private(set) var muted = false
    @Published private(set) var paused = false
    @Published private(set) var visible = false

    private let cache = PHCachingImageManager()
    private let target = CGSize(width: 1600, height: 1600)
    private let options: PHImageRequestOptions = {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        return options
    }()
    private var requests: [PHImageRequestID] = []
    private var cached: [PHAsset] = []
    private var observations: [NSObjectProtocol] = []
    private var statusObservation: NSKeyValueObservation?
    private var hasFinalImage = false
    private var displayed: PreviewKey?
    private var previews: [PreviewKey: ThumbnailPreview] = [:]
    @Published private(set) var previous: ThumbnailPreview?
    @Published private(set) var next: ThumbnailPreview?

    func canReview(_ asset: PHAsset) -> Bool {
        displayed == PreviewKey(asset) && (asset.mediaType == .image ? image != nil : ready)
    }

    // Only three references survive a turn. Moving in either direction reuses the exact
    // same pixels until Photos returns the larger image. Video posters never unlock marking.
    func neighbors(of asset: PHAsset, before: PHAsset?, after: PHAsset?) {
        let window = [asset, before, after].compactMap { $0 }
        let keys = Set(window.map(PreviewKey.init))
        for key in previews.keys where !keys.contains(key) {
            previews.removeValue(forKey: key)?.cancel()
        }
        for item in window where previews[PreviewKey(item)] == nil {
            let small = ThumbnailPreview()
            previews[PreviewKey(item)] = small
            small.load(item, size: 384) { [weak self] key, image in
                guard let self, self.displayed == key, self.image == nil else { return }
                self.image = image
            }
        }
        previous = before.flatMap { previews[PreviewKey($0)] }
        next = after.flatMap { previews[PreviewKey($0)] }
    }

    private var audioActive = false

    func clear() {
        stop()
        setCache([])
        previous = nil
        next = nil
        previews.values.forEach { $0.cancel() }
        previews.removeAll()
    }

    private func stop() {
        displayed = nil
        generation = UUID()
        requests.forEach { cache.cancelImageRequest($0) }
        requests.removeAll()
        video = VideoAttempt()
        timer?.cancel()
        retryTask?.cancel()
        videoAsset = nil
        waitingToRetry = false
        detachPlayer()
        image = nil
        ready = false
        hasFinalImage = false
        failure = nil
        percent = nil
        slow = false
        paused = false
    }

    private func detachPlayer() {
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        observations.removeAll()
        statusObservation = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        releaseAudio()
    }

    func setVisible(_ visible: Bool) {
        self.visible = visible
        if visible, waitingToRetry, let videoAsset {
            waitingToRetry = false
            requestVideo(videoAsset)
        }
        syncPlayback()
    }

    func togglePlayback() {
        guard player != nil else { return }
        paused.toggle()
        syncPlayback()
    }

    func toggleMute() {
        muted.toggle()
        player?.isMuted = muted
    }

    private func syncPlayback() {
        guard visible, !paused, !failed, let player else {
            self.player?.pause()
            releaseAudio()
            return
        }
        #if os(iOS)
        if !audioActive {
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                try AVAudioSession.sharedInstance().setActive(true)
                audioActive = true
            } catch { /* Playback can still start with the system's current audio route. */ }
        }
        #endif
        player.play()
    }

    private func releaseAudio() {
        #if os(iOS)
        if audioActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioActive = false
        }
        #endif
    }

    func load(_ asset: PHAsset, from tile: ThumbnailPreview? = nil) {
        stop()
        let key = PreviewKey(asset)
        displayed = key
        if tile?.key == key { image = tile?.image }
        if image == nil { image = previews[key]?.image }
        let token = generation
        let video = asset.mediaType == .video
        let preview = options.copy() as! PHImageRequestOptions
        preview.isNetworkAccessAllowed = true
        requests.append(cache.requestImage(for: asset, targetSize: target, contentMode: .aspectFit, options: preview) { [weak self] image, info in
            let draft = info?[PHImageResultIsDegradedKey] as? Bool == true
            let success = info?[PHImageErrorKey] == nil && info?[PHImageCancelledKey] as? Bool != true
            Task { @MainActor in
                guard let self, self.generation == token, !self.hasFinalImage else { return }
                if let image, success, image.size.width > 0, image.size.height > 0 {
                    self.image = image
                    self.hasFinalImage = !draft
                    if !video { self.ready = !draft }
                } else if !draft && !video {
                    self.failure = "照片加载失败，请重试"
                }
            }
        })
        guard video else { return }
        videoAsset = asset
        requestVideo(asset)
    }

    private func requestVideo(_ asset: PHAsset) {
        let attempt = video.id
        percent = nil
        slow = false
        watchForDelay(attempt)
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.version = .current
        options.progressHandler = { [weak self] progress, _, _, _ in
            guard progress.isFinite else { return }
            let value = Int(min(1, max(0, progress)) * 100)
            Task { @MainActor in
                guard let self, self.video.id == attempt, !self.failed, !self.ready,
                      value > (self.percent ?? -1) else { return }
                self.percent = value
                self.slow = false
                self.watchForDelay(attempt)
            }
        }
        let receive: (AVPlayerItem?, [AnyHashable: Any]?) -> Void = { [weak self] item, info in
            let cancelled = info?[PHImageCancelledKey] as? Bool == true
            let error = info?[PHImageErrorKey] as? Error
            let inCloud = info?[PHImageResultIsInCloudKey] as? Bool == true
            Task { @MainActor in
                guard let self, self.video.id == attempt, !self.failed else { return }
                if let item, !cancelled, error == nil {
                    self.play(item, attempt: attempt)
                } else {
                    self.videoFailed(attempt, reason: cancelled ? .cancelled : .reason(error, inCloud: inCloud))
                }
            }
        }
        if video.fallback {
            // Ask Photos for the current edited asset instead of retrying a failed stream.
            options.deliveryMode = .highQualityFormat
            requests.append(cache.requestAVAsset(forVideo: asset, options: options) { value, mix, info in
                let item = value.map { AVPlayerItem(asset: $0) }
                item?.audioMix = mix
                receive(item, info)
            })
        } else {
            requests.append(cache.requestPlayerItem(forVideo: asset, options: options, resultHandler: receive))
        }
    }

    private func watchForDelay(_ attempt: UUID) {
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, let self, self.video.id == attempt, !self.ready else { return }
            self.slow = true // Do not cancel a slow cloud download.
        }
    }

    func displayedVideo(_ attempt: UUID) {
        guard video.id == attempt, !failed, player != nil else { return }
        timer?.cancel()
        ready = true
        slow = false
    }

    private func videoFailed(_ attempt: UUID, reason: VideoFailure) {
        guard video.id == attempt, !failed else { return }
        ready = false
        slow = false
        percent = nil
        timer?.cancel()
        detachPlayer()
        guard video.retry(after: reason) else {
            failure = reason.message
            return
        }
        let next = video.id
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, self.video.id == next, let asset = self.videoAsset else { return }
            if self.visible { self.requestVideo(asset) }
            else { self.waitingToRetry = true }
        }
    }

    private func play(_ item: AVPlayerItem, attempt: UUID) {
        let player = AVPlayer(playerItem: item)
        self.player = player
        player.isMuted = muted
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            if item.status == .failed {
                let reason = VideoFailure.reason(item.error)
                Task { @MainActor in self?.videoFailed(attempt, reason: reason) }
            }
        }
        let center = NotificationCenter.default
        observations.append(center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] notification in
            let reason = VideoFailure.reason(notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)
            Task { @MainActor in self?.videoFailed(attempt, reason: reason) }
        })
        observations.append(center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.video.id == attempt, let player = self.player else { return }
                let rewound = await player.seek(to: .zero)
                guard self.video.id == attempt else { return }
                if rewound { self.syncPlayback() }
                else { self.videoFailed(attempt, reason: .reason(player.error)) }
            }
        })
        syncPlayback()
    }

    // Only request cloud media for the displayed item. Keep overlapping local previews warm.
    func warm(_ assets: PHFetchResult<PHAsset>, around index: Int) {
        let range = max(0, index - 1)..<min(assets.count, index + 4)
        setCache(range.map { assets.object(at: $0) })
    }

    private func setCache(_ next: [PHAsset]) {
        let leaving = cached.filter { !next.contains($0) }
        let entering = next.filter { !cached.contains($0) }
        if !leaving.isEmpty { cache.stopCachingImages(for: leaving, targetSize: target, contentMode: .aspectFit, options: options) }
        if !entering.isEmpty { cache.startCachingImages(for: entering, targetSize: target, contentMode: .aspectFit, options: options) }
        cached = next
    }
}
