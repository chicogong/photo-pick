import SwiftUI
import Photos

@MainActor final class LibraryModel: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published private(set) var authorized = false
    @Published private(set) var catalog = AlbumCatalog()
    @Published private(set) var candidates: [PHAssetCollection] = []
    @Published private(set) var pending: PHAssetCollection?
    @Published private(set) var selected: AlbumNode?
    @Published private(set) var busy = false
    @Published private(set) var current: PHAsset?
    @Published private(set) var position = 0
    @Published private(set) var finished = false
    @Published private(set) var showsGrid = false
    @Published var protectFavorites = true
    @Published var error: String?
    @Published private(set) var assets: PHFetchResult<PHAsset>?
    @Published private var members: PHFetchResult<PHAsset>?
    @Published private var last: Decision?
    private struct Decision {
        let asset: PHAsset
        let addedTo: String?
    }

    let media = MediaController()
    let bookmarks = Bookmarks()
    private let library = PHPhotoLibrary.shared()
    private let defaults = UserDefaults.standard
    private var observing = false
    private var scan: Task<Void, Never>?
    private var gate = ReviewGate()
    private var needsRefresh = false

    var total: Int { assets?.count ?? 0 }
    var pendingCount: Int { members?.count ?? 0 }
    var isPendingView: Bool { pending != nil && selected?.id == pending?.localIdentifier }
    var hasUndo: Bool { last != nil }
    var canOperate: Bool { authorized && pending != nil && !busy && error == nil }
    var canChangeMembership: Bool {
        canOperate && !showsGrid && media.visible && media.ready && current != nil &&
        (isPendingView || !(protectFavorites && current?.isFavorite == true))
    }

    func authorize() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if status != .authorized {
            error = "请在系统设置的「隐私与安全性 → 照片」中允许完全访问。有限访问时无法核实全部相簿，筛选已暂停。"
        }
        refreshAccess()
    }

    func refreshAccess() {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            if authorized {
                resetBinding()
                catalog = AlbumCatalog()
                candidates = []
                authorized = false
            }
            return
        }
        if authorized, pending != nil { return }
        authorized = true
        if !observing { library.register(self); observing = true }
        refreshAlbums()
        if !busy, let id = defaults.string(forKey: "pendingAlbumID"), let album = destination(id) {
            bind(album)
        }
    }

    private func matchingAlbums() -> [PHAssetCollection] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", PendingAlbumPolicy.title)
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options)
        return (0..<albums.count).map { albums.object(at: $0) }
    }

    // Re-fetch by exact name AND verify the locally bound identifier before every write.
    private func destination(_ id: String) -> PHAssetCollection? {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return nil }
        let matches = matchingAlbums()
        guard matches.count == 1, let album = matches.first,
              PendingAlbumPolicy.accepts(title: album.localizedTitle,
                  regular: album.assetCollectionType == .album && album.assetCollectionSubtype == .albumRegular,
                  editable: album.canPerform(.addContent) && album.canPerform(.removeContent),
                  id: album.localIdentifier, boundID: id) else { return nil }
        return album
    }

    func refreshAlbums() {
        candidates = matchingAlbums()
        catalog = AlbumCatalog.load()
    }

    private func resetBinding() {
        scan?.cancel()
        media.clear()
        showsGrid = false
        pending = nil
        selected = nil
        members = nil
        assets = nil
        current = nil
        last = nil
        gate = ReviewGate()
    }

    private func invalidDestination() {
        resetBinding()
        defaults.removeObject(forKey: "pendingAlbumID")
        refreshAccess()
        error = "待删除相簿已变化、重名或不可编辑。请在「照片」中核对后重新绑定。"
    }

    func bind(_ candidate: PHAssetCollection) {
        guard !busy, let album = destination(candidate.localIdentifier) else { invalidDestination(); return }
        pending = album
        members = PHAsset.fetchAssets(in: album, options: nil)
        defaults.set(album.localIdentifier, forKey: "pendingAlbumID")
        let saved = defaults.string(forKey: "lastSource") ?? "all"
        if saved == album.localIdentifier { openPending() }
        else { select(catalog.find(saved) ?? .all) }
    }

    func createPending() async {
        guard !busy, pending == nil, PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        candidates = matchingAlbums()
        guard candidates.isEmpty else { return }
        busy = true
        var id: String?
        do {
            try await library.performChanges {
                id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: PendingAlbumPolicy.title)
                    .placeholderForCreatedAssetCollection.localIdentifier
            }
            busy = false
            guard let id, let album = destination(id) else { invalidDestination(); return }
            refreshAlbums()
            bind(album)
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    func select(_ node: AlbumNode) {
        guard canOperate, node.children == nil, selected?.id != node.id else { return }
        last = nil
        selected = node
        assets = node.fetchAssets()
        defaults.set(node.id, forKey: "lastSource")
        seek(savedStart())
    }

    func openPending() {
        if let pending { select(AlbumNode(id: pending.localIdentifier, title: "待删除", collection: pending)) }
    }

    func openGrid() {
        guard canOperate, total > 0 else { return }
        showsGrid = true
        media.setVisible(false)
        media.clear()
    }

    func closeGrid() {
        showsGrid = false
        if let current, let assets, position > 0, position <= total {
            media.load(current)
            media.warm(assets, around: position - 1)
        }
    }

    func isMarked(_ asset: PHAsset) -> Bool {
        !isPendingView && members?.contains(asset) == true
    }

    // Resolve the tapped identity in the current snapshot instead of trusting a grid index.
    func jump(to asset: PHAsset, in source: String) -> Bool {
        guard canOperate, showsGrid, selected?.id == source, let assets,
              PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized,
              !isMarked(asset), asset.mediaType == .image || asset.mediaType == .video else { return false }
        let index = assets.index(of: asset)
        guard index != NSNotFound, assets.object(at: index).localIdentifier == asset.localIdentifier else { return false }
        if current?.localIdentifier != asset.localIdentifier {
            last = nil
            seek(index)
        }
        return true
    }

    private func savedStart() -> Int {
        guard let selected, let assets, let saved = bookmarks[selected.id] else { return 0 }
        if assets.count > saved.index, saved.index >= 0,
           assets.object(at: saved.index).localIdentifier == saved.id {
            return saved.start(resolved: saved.index, count: total)
        }
        let asset = PHAsset.fetchAssets(withLocalIdentifiers: [saved.id], options: nil).firstObject
        return saved.start(resolved: asset.map { assets.index(of: $0) }, count: total)
    }

    private func save(_ asset: PHAsset, index: Int, completed: Bool) {
        guard let selected else { return }
        let value = Bookmark(id: asset.localIdentifier, index: index, completed: completed)
        bookmarks.save(value, in: selected.id)
    }

    // PhotoKit fetch results stay lazy. Yield between batches in long runs of already marked items.
    private func seek(_ start: Int, step: Int = 1) {
        scan?.cancel()
        scan = nil
        guard let assets else { return }
        let lower = max(0, step == 1 ? start : start - 47)
        let upper = min(total, step == 1 ? start + 48 : start + 1)
        let next = ReviewCursor.next(count: max(0, upper - lower), startingAt: start - lower, step: step) { offset in
            let a = assets.object(at: lower + offset)
            return (a.mediaType == .image || a.mediaType == .video) &&
                (isPendingView || members?.contains(a) == false)
        }
        if let next {
            let index = lower + next
            let asset = assets.object(at: index)
            position = index + 1
            finished = false
            current = asset
            gate.show(asset.localIdentifier)
            save(asset, index: index, completed: false)
            if !showsGrid {
                media.load(asset)
                media.warm(assets, around: index)
            }
        } else if (step == 1 && upper < total) || (step == -1 && lower > 0) {
            if step == 1 { current = nil; finished = false; media.clear() }
            scan = Task { [weak self] in
                await Task.yield()
                if !Task.isCancelled { self?.seek(step == 1 ? upper : lower - 1, step: step) }
            }
        } else if step == 1 {
            media.clear()
            gate.show(nil)
            current = nil
            position = total
            finished = true
            if let anchor = assets.lastObject { save(anchor, index: total - 1, completed: true) }
        }
    }

    func restart() { if canOperate { last = nil; seek(0) } }

    func perform(_ action: ReviewAction, token: UUID) {
        guard canOperate, !showsGrid, media.visible, token == media.generation else { return }
        switch action {
        case .mark:
            guard !isPendingView, canChangeMembership, let current else { return }
            gate.loaded(current.localIdentifier)
            guard let id = gate.begin() else { return }
            change(current, adding: true, token: token, gateID: id)
        case .keep:
            guard let current else { return }
            last = Decision(asset: current, addedTo: nil)
            seek(position)
        case .next:
            if current != nil { seek(position) }
        case .previous:
            guard finished || current != nil else { return }
            seek(finished ? total - 1 : position - 2, step: -1)
        case .undo:
            guard let last else { return }
            if let albumID = last.addedTo {
                guard pending?.localIdentifier == albumID else { return }
                change(last.asset, adding: false, token: token)
            } else {
                self.last = nil
                let i = assets?.index(of: last.asset) ?? NSNotFound
                if i != NSNotFound { seek(i) }
            }
        }
    }

    func removeCurrent(token: UUID) {
        guard token == media.generation, isPendingView, canChangeMembership, let current else { return }
        change(current, adding: false, token: token)
    }

    private func change(_ asset: PHAsset, adding: Bool, token: UUID, gateID: String? = nil) {
        guard let albumID = pending?.localIdentifier else { return }
        // Lock synchronously, before yielding to PhotoKit or another key event.
        busy = true
        scan?.cancel()
        scan = nil
        Task {
            defer {
                busy = false
                if let gateID { gate.finish(gateID) }
                if needsRefresh { needsRefresh = false; reconcile() }
            }
            guard media.visible, token == media.generation else { return }
            guard let album = destination(albumID) else { invalidDestination(); return }
            let id = asset.localIdentifier
            guard let fresh = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
                  !adding || fresh.modificationDate == asset.modificationDate,
                  !(adding && protectFavorites && fresh.isFavorite),
                  PHAsset.fetchAssets(in: album, options: nil).contains(fresh) != adding else {
                needsRefresh = true
                error = "照片或标记已变化，请核对当前状态。"
                return
            }
            do {
                try await library.performChanges {
                    let request = PHAssetCollectionChangeRequest(for: album)
                    if adding { request?.addAssets([fresh] as NSArray) }
                    else { request?.removeAssets([fresh] as NSArray) }
                }
                guard token == media.generation, pending?.localIdentifier == albumID,
                      let latest = destination(albumID) else { invalidDestination(); return }
                let verified = PHAsset.fetchAssets(in: latest, options: nil)
                guard verified.contains(fresh) == adding else {
                    error = "无法确认相簿变更，请检查「照片」中的标记。"
                    return
                }
                members = verified
                last = adding ? Decision(asset: fresh, addedTo: albumID) : nil
                if isPendingView, let selected {
                    assets = selected.fetchAssets()
                    seek(max(0, min(position - 1, total - 1)))
                } else if let assets {
                    let anchor = assets.index(of: fresh)
                    if anchor != NSNotFound { seek(anchor + (adding ? 1 : 0)) }
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in self?.apply(changeInstance) }
    }

    private func apply(_ change: PHChange) {
        refreshAccess()
        guard authorized, let pending else { return }
        let changed = assets.flatMap { change.changeDetails(for: $0) }
        guard changed != nil || change.changeDetails(for: pending) != nil ||
                members.flatMap({ change.changeDetails(for: $0) }) != nil ||
                selected?.collection.flatMap({ change.changeDetails(for: $0) }) != nil else { return }
        if busy { needsRefresh = true; return }
        reconcile(source: changed?.fetchResultAfterChanges ?? assets)
    }

    private func reconcile(source updated: PHFetchResult<PHAsset>? = nil) {
        guard let pending, let selected else { return }
        guard let album = destination(pending.localIdentifier) else { invalidDestination(); return }
        self.pending = album
        members = PHAsset.fetchAssets(in: album, options: nil)
        if let last, last.addedTo != nil, members?.contains(last.asset) == false { self.last = nil }
        if let source = selected.collection,
           PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [source.localIdentifier], options: nil).count == 0 {
            refreshAlbums()
            media.clear()
            current = nil
            self.selected = nil
            last = nil
            scan?.cancel()
            error = "原相簿已不可用，请重新选择。"
            return
        }
        let result = updated ?? selected.fetchAssets()
        assets = result
        guard let current else { seek(savedStart()); return }
        let index = result.index(of: current)
        if index == NSNotFound { seek(max(0, position - 1)) }
        else if !isPendingView && members?.contains(current) == true { seek(index + 1) }
        else {
            let fresh = result.object(at: index)
            if current.modificationDate != fresh.modificationDate { seek(index) }
            else {
                position = index + 1
                self.current = fresh
                save(fresh, index: index, completed: false)
            }
        }
    }
}
