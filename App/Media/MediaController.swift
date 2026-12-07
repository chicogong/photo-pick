import SwiftUI
import Photos
import AVFoundation
import Observation
#if os(macOS)
typealias PlatformImage = NSImage
#else
typealias PlatformImage = UIImage
#endif

@MainActor @Observable final class MediaController {
    private(set) var generation = UUID()
    private(set) var image: PlatformImage?
    private(set) var player: AVPlayer?
    private(set) var ready = false
    private(set) var failure: String?
    private(set) var video = VideoAttempt()
    private(set) var percent: Int?
    private(set) var slow = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var videoAsset: PHAsset?
    @ObservationIgnored private var waitingToRetry = false
    var failed: Bool { failure != nil }
    private(set) var muted = false
    private(set) var paused = false
    private(set) var visible = false

    private let cache: PHCachingImageManager

    #if os(iOS)
    private let lookAhead: PhoneLookAhead
    @ObservationIgnored private var candidate: PHAsset?
    @ObservationIgnored private var forward = true

    private func scheduleLookAhead() {
        guard visible, ready else { lookAhead.clear(); return }
        lookAhead.select(candidate, preview: forward ? next : previous)
    }

    func releaseNeighbors() {
        lookAhead.clear()
        candidate = nil
        for key in previews.keys where key != displayed { previews.removeValue(forKey: key)?.cancel() }
        previous = nil
        next = nil
    }
    #endif

    init(cache: PHCachingImageManager = PHCachingImageManager()) {
        self.cache = cache
        #if os(iOS)
        lookAhead = PhoneLookAhead(manager: cache)
        #endif
    }
    private let target = CGSize(width: 1600, height: 1600)
    private let options: PHImageRequestOptions = {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        return options
    }()
    @ObservationIgnored private var requests: [PHImageRequestID] = []
    #if os(macOS)
    @ObservationIgnored private var cached: [PHAsset] = []
    #endif
    @ObservationIgnored private var networkPhotoRequest: PHImageRequestID?
    @ObservationIgnored private var observations: [NSObjectProtocol] = []
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var hasFinalImage = false
    @ObservationIgnored private var detailTask: Task<Void, Never>?
    @ObservationIgnored private var waitingPhoto: PHAsset?
    @ObservationIgnored private var cloudFallback: Task<Void, Never>?
    private var displayed: PreviewKey?
    @ObservationIgnored private var previews: [PreviewKey: ThumbnailPreview] = [:]
    private(set) var previous: ThumbnailPreview?
    private(set) var next: ThumbnailPreview?

    func canReview(_ asset: PHAsset) -> Bool {
        displayed == PreviewKey(asset) && (asset.mediaType == .image ? image != nil : ready)
    }

    // Only three references survive a turn. Moving in either direction reuses the exact
    // same pixels until Photos returns the larger image. Video posters never unlock marking.
    func neighbors(of asset: PHAsset, before: PHAsset?, after: PHAsset?) {
        let window = [asset, before, after].compactMap { $0 }
        #if os(macOS)
        setCache(window)
        #endif
        let keys = Set(window.map(PreviewKey.init))
        for key in previews.keys where !keys.contains(key) {
            previews.removeValue(forKey: key)?.cancel()
        }
        for item in window where previews[PreviewKey(item)] == nil {
            let small = ThumbnailPreview()
            previews[PreviewKey(item)] = small
            small.load(item, size: 560) { [weak self] key, image in
                guard let self, self.displayed == key, self.image == nil else { return }
                self.image = image
            }
        }
        let left = before.flatMap { previews[PreviewKey($0)] }
        let right = after.flatMap { previews[PreviewKey($0)] }
        if previous !== left { previous = left }
        if next !== right { next = right }
        #if os(iOS)
        candidate = forward ? after : before
        scheduleLookAhead()
        #endif
    }

    @ObservationIgnored private var audioActive = false

    func clear() {
        stop()
        #if os(macOS)
        setCache([])
        #endif
        previous = nil
        next = nil
        previews.values.forEach { $0.cancel() }
        previews.removeAll()
    }

    private func stop() {
        #if os(iOS)
        lookAhead.clear()
        candidate = nil
        #endif
        detailTask?.cancel()
        detailTask = nil
        cloudFallback?.cancel()
        cloudFallback = nil
        waitingPhoto = nil
        displayed = nil
        generation = UUID()
        requests.forEach { cache.cancelImageRequest($0) }
        requests.removeAll()
        networkPhotoRequest = nil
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
        #if os(iOS)
        scheduleLookAhead()
        #endif
        if visible, let waitingPhoto { scheduleCloudFallback(waitingPhoto, token: generation) }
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
        let key = PreviewKey(asset)
        #if os(iOS)
        forward = previous?.key != key
        #endif
        stop()
        displayed = key
        if tile?.key == key { image = tile?.image }
        if image == nil { image = previews[key]?.image }
        let token = generation
        if asset.mediaType == .video {
            requestPhoto(asset, token: token, network: false)
            videoAsset = asset
            requestVideo(asset)
        } else if image == nil {
            requestPhoto(asset, token: token, network: false)
        } else {
            // Show the known preview immediately. Quick swipes can skip this upgrade.
            detailTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled, let self, generation == token else { return }
                requestPhoto(asset, token: token, network: false)
            }
        }
    }

    private func requestPhoto(_ asset: PHAsset, token: UUID, network: Bool) {
        // Local and cloud reads both use the same display size.
        let requestOptions = options.copy() as! PHImageRequestOptions
        requestOptions.isNetworkAccessAllowed = network
        if network {
            requestOptions.progressHandler = { [weak self] progress, _, _, _ in
                guard progress.isFinite else { return }
                let value = Int(min(1, max(0, progress)) * 100)
                Task { @MainActor in
                    guard let self, self.generation == token, !self.failed, !self.ready,
                          value > (self.percent ?? -1) else { return }
                    self.percent = value
                }
            }
        }
        let request = cache.requestImage(for: asset, targetSize: target, contentMode: .aspectFit,
                                         options: requestOptions) { [weak self] result, info in
            let draft = info?[PHImageResultIsDegradedKey] as? Bool == true
            let cancelled = info?[PHImageCancelledKey] as? Bool == true
            let valid = info?[PHImageErrorKey] == nil
            Task { @MainActor in
                guard let self, self.generation == token, !self.hasFinalImage, !cancelled else { return }
                if let result, valid, result.size.width > 0, result.size.height > 0 {
                    // Keep an already rendered preview until a better version arrives.
                    if !draft || self.image == nil { self.image = result }
                    if !draft {
                        self.hasFinalImage = true
                        self.cloudFallback?.cancel()
                        if !network, let cloud = self.networkPhotoRequest { self.cache.cancelImageRequest(cloud) }
                        self.networkPhotoRequest = nil
                        self.waitingPhoto = nil
                        if asset.mediaType == .image {
                            self.ready = true
                            self.failure = nil
                            #if os(iOS)
                            self.scheduleLookAhead()
                            #endif
                        }
                        return
                    }
                }
                guard asset.mediaType == .image else { return }
                if !network { self.scheduleCloudFallback(asset, token: token) }
                else if !draft { self.failure = "照片加载失败，请重试" }
            }
        }
        requests.append(request)
        if network { networkPhotoRequest = request }
    }

    private func scheduleCloudFallback(_ asset: PHAsset, token: UUID) {
        waitingPhoto = asset
        guard visible, cloudFallback == nil else { return }
        cloudFallback = Task { [weak self] in
            // A local opportunistic callback can still deliver the final image.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self, generation == token, !hasFinalImage else { return }
            guard visible else {
                cloudFallback = nil
                return
            }
            waitingPhoto = nil
            requestPhoto(asset, token: token, network: true)
        }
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
        #if os(iOS)
        scheduleLookAhead()
        #endif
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

    #if os(macOS)
    private func setCache(_ next: [PHAsset]) {
        let leaving = cached.filter { !next.contains($0) }
        let entering = next.filter { !cached.contains($0) }
        if !leaving.isEmpty { cache.stopCachingImages(for: leaving, targetSize: target, contentMode: .aspectFit, options: options) }
        if !entering.isEmpty { cache.startCachingImages(for: entering, targetSize: target, contentMode: .aspectFit, options: options) }
        cached = next
    }
    #endif
}
