import SwiftUI
import Photos
import AVFoundation
#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

struct AlbumNode: Identifiable {
    let id: String
    let title: String
    let collection: PHAssetCollection?
    let children: [AlbumNode]?
}

@MainActor final class LibraryModel: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published var authorized = false
    @Published var nodes: [AlbumNode] = []
    @Published var candidates: [PHAssetCollection] = []
    @Published var pending: PHAssetCollection?
    @Published var pendingCount = 0
    @Published var selected: AlbumNode?
    @Published var image: PlatformImage?
    @Published var videoReady = false
    @Published var error: String?
    @Published var busy = false
    @Published var canMark = false
    @Published var current: PHAsset?
    @Published var position = 0
    @Published var total = 0
    @Published var finished = false
    @Published var loading = false
    @Published var muted = false
    @Published var protectFavorites = true
    let player = AVPlayer()
    private let library = PHPhotoLibrary.shared()
    private let cache = PHCachingImageManager()
    private let target = CGSize(width: 1600, height: 1600)
    private let imageOptions: PHImageRequestOptions = {
        let o = PHImageRequestOptions(); o.isNetworkAccessAllowed = true; o.deliveryMode = .opportunistic; o.resizeMode = .fast; return o
    }()
    private var assets: PHFetchResult<PHAsset>?
    private var pendingAssets: PHFetchResult<PHAsset>?
    private var pendingIDs = Set<String>()
    private var cached: [PHAsset] = []
    private var gate = ReviewGate()
    private var imageRequest: PHImageRequestID?
    private var videoRequest: PHImageRequestID?
    private var generation = UUID()
    private var playbackObserver: NSObjectProtocol?
    private var statusObserver: NSKeyValueObservation?
    private var observed = false
    private var undoID: String?
    private var undoAlbumID: String?
    private var index = 0
    private var imageLoaded = false
    private var active = true
    var isPendingView: Bool { selected?.id == pending?.localIdentifier }
    var hasUndo: Bool { undoID != nil }
    var canOperate: Bool { authorized && pending != nil && !busy }
    private let defaults = UserDefaults.standard

    func start() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorized = status == .authorized
        guard authorized else { error = "需要完整照片访问权限。请在系统设置中授权；有限访问无法可靠整理全部相簿。"; return }
        if !observed { library.register(self); observed = true }
        refreshAlbums()
        if let id = defaults.string(forKey: "pendingAlbumID"), let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject, album.canPerform(.addContent), album.canPerform(.removeContent) {
            bind(album)
        } else { pending = nil; candidates = allOrdinaryAlbums().filter { $0.localizedTitle == "待删除" || $0.localizedTitle == "SwipeClean · 待删除" } }
    }
    private func allOrdinaryAlbums() -> [PHAssetCollection] {
        let result = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var values: [PHAssetCollection] = []
        result.enumerateObjects { item, _, _ in if item.canPerform(.addContent) && item.canPerform(.removeContent) { values.append(item) } }
        return values
    }
    private func tree(_ result: PHFetchResult<PHCollection>) -> [AlbumNode] {
        var values: [AlbumNode] = []
        result.enumerateObjects { item, _, _ in
            if let folder = item as? PHCollectionList {
                values.append(AlbumNode(id: folder.localIdentifier, title: folder.localizedTitle ?? "文件夹", collection: nil, children: self.tree(PHCollection.fetchCollections(in: folder, options: nil))))
            } else if let album = item as? PHAssetCollection, album.assetCollectionSubtype == .albumRegular {
                values.append(AlbumNode(id: album.localIdentifier, title: album.localizedTitle ?? "相簿", collection: album, children: nil))
            }
        }
        return values
    }
    private func refreshAlbums() {
        nodes = [AlbumNode(id: "all", title: "全部照片", collection: nil, children: nil), AlbumNode(id: "videos", title: "视频", collection: nil, children: nil), AlbumNode(id: "screenshots", title: "截图", collection: nil, children: nil)] + tree(PHCollectionList.fetchTopLevelUserCollections(with: nil))
    }
    func bind(_ album: PHAssetCollection) {
        guard album.assetCollectionType == .album, album.assetCollectionSubtype == .albumRegular, album.canPerform(.addContent), album.canPerform(.removeContent) else { error = "只能绑定可编辑的普通相簿。"; return }
        pending = album; defaults.set(album.localIdentifier, forKey: "pendingAlbumID"); candidates = []; refreshPending()
        if selected == nil && !busy { select(nodes[0]) }
    }
    func createPending() async {
        guard authorized, pending == nil, !busy else { return }; busy = true; defer { busy = false }
        var id: String?
        do {
            try await library.performChanges { id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "SwipeClean · 待删除").placeholderForCreatedAssetCollection.localIdentifier }
            guard let id, let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else { error = "创建后无法读取相簿，请重新授权并选择。"; return }
            bind(album)
        } catch { self.error = error.localizedDescription }
    }
    private func refreshPending() {
        guard let pending else { pendingIDs = []; pendingAssets = nil; pendingCount = 0; return }
        let result = PHAsset.fetchAssets(in: pending, options: nil)
        var ids = Set<String>(); result.enumerateObjects { item, _, _ in ids.insert(item.localIdentifier) }
        pendingAssets = result; pendingIDs = ids; pendingCount = result.count
    }
    private func options(_ node: AlbumNode) -> PHFetchOptions {
        let o = PHFetchOptions(); o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        if node.id == "videos" { o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue) }
        if node.id == "screenshots" { o.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0", Int(PHAssetMediaSubtype.photoScreenshot.rawValue)) }
        return o
    }
    func select(_ node: AlbumNode) {
        guard canOperate, node.children == nil else { return }
        selected = node; let o = options(node)
        assets = node.collection.map { PHAsset.fetchAssets(in: $0, options: o) } ?? PHAsset.fetchAssets(with: o)
        total = assets?.count ?? 0
        var start = 0
        if let saved = defaults.string(forKey: "cursor." + node.id), let asset = PHAsset.fetchAssets(withLocalIdentifiers: [saved], options: nil).firstObject, let result = assets {
            let i = result.index(of: asset); if i != NSNotFound { start = i }
        }
        seek(start)
    }
    func openPending() { if let pending { select(AlbumNode(id: pending.localIdentifier, title: "待删除", collection: pending, children: nil)) } }
    private func seek(_ start: Int, step: Int = 1) {
        guard let assets else { return }
        let next = ReviewCursor.next(count: assets.count, startingAt: start, step: step) { i in
            let a = assets.object(at: i)
            return (a.mediaType == .image || a.mediaType == .video) && (self.isPendingView || !self.pendingIDs.contains(a.localIdentifier))
        }
        guard let next else {
            if step < 0 { return }
            stopMedia(); current = nil; gate.show(nil); canMark = false; loading = false; finished = true; return
        }
        index = next; position = next + 1; finished = false
        let a = assets.object(at: next); current = a
        if let selected { defaults.set(a.localIdentifier, forKey: "cursor." + selected.id) }
        load(a); warm(assets, around: next)
    }
    func next() { guard !busy else { return }; seek(index + 1) }
    func previous() { guard !busy else { return }; seek(finished ? total - 1 : index - 1, step: -1) }
    func restart() { guard !busy else { return }; seek(0) }
    private func stopMedia() {
        generation = UUID(); if let imageRequest { cache.cancelImageRequest(imageRequest) }; if let videoRequest { cache.cancelImageRequest(videoRequest) }
        imageRequest = nil; videoRequest = nil; statusObserver = nil
        if let playbackObserver { NotificationCenter.default.removeObserver(playbackObserver) }; playbackObserver = nil
        player.pause(); player.replaceCurrentItem(with: nil); image = nil; videoReady = false; imageLoaded = false
    }
    func suspend() { active = false; player.pause() }
    func resume() { active = true; if videoReady { player.play() } }
    func togglePlayback() { guard videoReady else { return }; if player.rate == 0 { player.play() } else { player.pause() } }
    func toggleMute() { muted.toggle(); player.isMuted = muted }
    func toggleProtection() { protectFavorites.toggle(); updateGate() }
    private func updateGate() {
        if let a = current, imageLoaded && (a.mediaType != .video || videoReady) { gate.loaded(a.localIdentifier) }
        canMark = current != nil && imageLoaded && (current?.mediaType != .video || videoReady) && !busy && pending != nil && !isPendingView && !(protectFavorites && current?.isFavorite == true)
        loading = !imageLoaded || (current?.mediaType == .video && !videoReady)
    }
    private func load(_ a: PHAsset) {
        stopMedia(); gate.show(a.localIdentifier); canMark = false; loading = true
        let token = generation; let id = a.localIdentifier
        let opts = imageOptions
        imageRequest = cache.requestImage(for: a, targetSize: target, contentMode: .aspectFit, options: opts) { [weak self] img, info in
            let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) == true
            let cancelled = (info?[PHImageCancelledKey] as? Bool) == true
            Task { @MainActor in
                guard let self, self.generation == token, self.current?.localIdentifier == id, !cancelled else { return }
                if degraded && self.imageLoaded { return }
                if let img { self.image = img; if !degraded { self.imageLoaded = true }; self.updateGate() }
                else if !degraded { self.error = "无法读取当前照片；不会标记该照片。" }
            }
        }
        guard a.mediaType == .video else { return }
        let v = PHVideoRequestOptions(); v.isNetworkAccessAllowed = true; v.deliveryMode = .automatic
        videoRequest = cache.requestPlayerItem(forVideo: a, options: v) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, self.generation == token, self.current?.localIdentifier == id else { return }
                guard let item else { self.error = "视频加载失败，可跳过或重试。"; return }
                self.player.replaceCurrentItem(with: item); self.player.isMuted = self.muted
                #if os(iOS)
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                try? AVAudioSession.sharedInstance().setActive(true)
                #endif
                self.statusObserver = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
                    Task { @MainActor in
                        guard let self, self.generation == token else { return }
                        if item.status == .readyToPlay { self.videoReady = true; self.updateGate(); if self.active { self.player.play() } }
                        if item.status == .failed { self.error = "视频无法播放。" }
                    }
                }
                self.playbackObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                    Task { @MainActor in guard let self, self.generation == token else { return }; self.player.seek(to: .zero); if self.active { self.player.play() } }
                }
            }
        }
    }
    private func warm(_ result: PHFetchResult<PHAsset>, around i: Int) {
        cache.stopCachingImages(for: cached, targetSize: target, contentMode: .aspectFit, options: imageOptions)
        let lower = max(0, i - 2), upper = min(result.count, i + 9)
        cached = (lower..<upper).map { result.object(at: $0) }
        cache.startCachingImages(for: cached, targetSize: target, contentMode: .aspectFit, options: imageOptions)
    }
    func requestMark() {
        let token = generation
        let expected = current?.localIdentifier
        Task { await mark(expected: expected, token: token) }
    }
    private func mark(expected: String?, token: UUID) async {
        guard generation == token, current?.localIdentifier == expected, PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, canMark, let album = pending, let asset = current, let id = gate.begin(), asset.localIdentifier == id else { return }
        busy = true; canMark = false; defer { busy = false; gate.finish(id); if current != nil { updateGate() } }
        guard let fresh = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject, !(protectFavorites && fresh.isFavorite), album.canPerform(.addContent), !pendingIDs.contains(id) else { error = "照片或相簿已变化，请重新选择。"; return }
        do {
            try await library.performChanges { PHAssetCollectionChangeRequest(for: album)?.addAssets([fresh] as NSArray) }
            // Verify membership rather than treating a no-op transaction as success.
            let latest = PHAsset.fetchAssets(in: album, options: nil)
            guard latest.index(of: fresh) != NSNotFound else { error = "未确认相簿写入，请重试。"; return }
            pendingIDs.insert(id); pendingAssets = latest; pendingCount = latest.count
            undoID = id; undoAlbumID = album.localIdentifier
            let anchor = assets?.index(of: fresh) ?? NSNotFound
            seek(anchor == NSNotFound ? min(index, total) : anchor + 1)
        } catch { self.error = error.localizedDescription }
    }
    func undo() async { if let id = undoID, pending?.localIdentifier == undoAlbumID { await unmark(id) } }
    func unmarkCurrent() async { if isPendingView, let id = current?.localIdentifier { await unmark(id) } }
    private func unmark(_ id: String) async {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, !busy, let album = pending, pendingIDs.contains(id), let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject, album.canPerform(.removeContent) else { return }
        busy = true; defer { busy = false; if current != nil { updateGate() } }
        do {
            try await library.performChanges { PHAssetCollectionChangeRequest(for: album)?.removeAssets([a] as NSArray) }
            let latest = PHAsset.fetchAssets(in: album, options: nil)
            guard latest.index(of: a) == NSNotFound else { error = "未确认撤销。"; return }
            pendingIDs.remove(id); pendingAssets = latest; pendingCount = latest.count
            undoID = nil; undoAlbumID = nil
            if isPendingView { assets = PHAsset.fetchAssets(in: album, options: selected.map(options)); total = assets?.count ?? 0; seek(index) }
            else if let assets { let old = assets.index(of: a); if old != NSNotFound { seek(old) } }
        } catch { self.error = error.localizedDescription }
    }
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in self?.apply(changeInstance) }
    }
    private func apply(_ change: PHChange) {
        if let pending, let details = change.changeDetails(for: pending), details.objectWasDeleted {
            self.pending = nil; selected = nil; stopMedia(); current = nil; gate.show(nil); canMark = false; error = "待删除相簿已被删除，请重新打开应用并绑定。"; return
        }
        if let result = pendingAssets, let details = change.changeDetails(for: result) {
            if details.hasIncrementalChanges {
                for a in details.removedObjects { pendingIDs.remove(a.localIdentifier) }
                for a in details.insertedObjects { pendingIDs.insert(a.localIdentifier) }
                pendingAssets = details.fetchResultAfterChanges; pendingCount = details.fetchResultAfterChanges.count
            } else { refreshPending() }
        }
        if let result = assets, let details = change.changeDetails(for: result) {
            assets = details.fetchResultAfterChanges; total = assets?.count ?? 0
            if !busy, let current, let assets {
                let i = assets.index(of: current); if i == NSNotFound || (!isPendingView && pendingIDs.contains(current.localIdentifier)) { seek(min(index, total)) } else { index = i; position = i + 1; self.current = assets.object(at: i); updateGate() }
            }
        }
        if !busy, let current, !isPendingView, pendingIDs.contains(current.localIdentifier) { seek(index + 1) }
    }
    func reloadAlbums() { refreshAlbums() }
}
