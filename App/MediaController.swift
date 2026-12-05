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
    @Published private(set) var failed = false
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
    private var audioActive = false

    func clear() {
        stop()
        setCache([])
    }

    private func stop() {
        generation = UUID()
        requests.forEach { cache.cancelImageRequest($0) }
        requests.removeAll()
        observations.forEach { NotificationCenter.default.removeObserver($0) }
        observations.removeAll()
        statusObservation = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        releaseAudio()
        image = nil
        ready = false
        hasFinalImage = false
        failed = false
        paused = false
    }

    func setVisible(_ visible: Bool) {
        self.visible = visible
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

    func load(_ asset: PHAsset) {
        stop()
        let token = generation
        let video = asset.mediaType == .video
        let preview = options.copy() as! PHImageRequestOptions
        preview.isNetworkAccessAllowed = true
        requests.append(cache.requestImage(for: asset, targetSize: target, contentMode: .aspectFit, options: preview) { [weak self] image, info in
            let draft = info?[PHImageResultIsDegradedKey] as? Bool == true
            let success = info?[PHImageErrorKey] == nil && info?[PHImageCancelledKey] as? Bool != true
            Task { @MainActor in
                guard let self, self.generation == token, !self.hasFinalImage else { return }
                if let image, success {
                    self.image = image
                    self.hasFinalImage = !draft
                    if !video { self.ready = !draft }
                } else if !draft && !video {
                    self.fail(token)
                }
            }
        })
        guard video else { return }
        let videoOptions = PHVideoRequestOptions()
        videoOptions.isNetworkAccessAllowed = true
        requests.append(cache.requestPlayerItem(forVideo: asset, options: videoOptions) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.generation == token else { return }
                guard let item else { self.fail(token); return }
                self.play(item, token: token)
            }
        })
    }

    // The video layer, not the poster or a ready player item, signals the first displayable frame.
    func displayedVideo(_ token: UUID) {
        if generation == token && !failed && player != nil { ready = true }
    }

    private func fail(_ token: UUID) {
        guard generation == token else { return }
        failed = true
        ready = false
        syncPlayback()
    }

    private func play(_ item: AVPlayerItem, token: UUID) {
        let player = AVPlayer(playerItem: item)
        self.player = player
        player.isMuted = muted
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            if item.status == .failed { Task { @MainActor in self?.fail(token) } }
        }
        let center = NotificationCenter.default
        observations.append(center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.fail(token) }
        })
        observations.append(center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == token, let player = self.player else { return }
                let rewound = await player.seek(to: .zero)
                guard self.generation == token else { return }
                if rewound { self.syncPlayback() } else { self.fail(token) }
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

#if os(macOS)
typealias NativeView = NSView
typealias NativeRepresentable = NSViewRepresentable
#else
typealias NativeView = UIView
typealias NativeRepresentable = UIViewRepresentable
#endif

// No transport overlay over the swipe target. Each generation gets its own layer.
struct Movie: NativeRepresentable {
    let player: AVPlayer
    let displayed: @MainActor () -> Void

    final class Surface: NativeView {
        var observation: NSKeyValueObservation?
        #if os(iOS)
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        #endif
    }

    private func surface() -> Surface {
        let view = Surface(frame: .zero)
        #if os(macOS)
        let layer = AVPlayerLayer()
        view.layer = layer
        view.wantsLayer = true
        #else
        let layer = view.layer as! AVPlayerLayer
        #endif
        view.observation = layer.observe(\.isReadyForDisplay, options: [.new]) { layer, _ in
            if layer.isReadyForDisplay { Task { @MainActor in displayed() } }
        }
        layer.player = player
        return view
    }

    #if os(macOS)
    func makeNSView(context: Context) -> Surface { surface() }
    func updateNSView(_ nsView: Surface, context: Context) {}
    #else
    func makeUIView(context: Context) -> Surface { surface() }
    func updateUIView(_ uiView: Surface, context: Context) {}
    #endif
}
