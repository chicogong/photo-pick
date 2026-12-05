import SwiftUI
import Photos
import Observation

@MainActor @Observable final class LibraryModel: NSObject, PHPhotoLibraryChangeObserver {
    private(set) var authorized = false
    private(set) var catalog = AlbumCatalog()
    private(set) var candidates: [PHAssetCollection] = []
    private(set) var pending: PHAssetCollection?
    private(set) var temporary: PHAssetCollection?
    private var savedMembers: PHFetchResult<PHAsset>?
    var temporaryPrompt: TemporaryPrompt?
    struct TemporaryPrompt {
        let existingID: String?
        let token: UUID? // nil when opened from the sidebar, without a photo to add
    }
    private(set) var selected: AlbumNode?
    private(set) var busy = false
    private(set) var current: PHAsset?
    private(set) var position = 0
    private(set) var finished = false
    private(set) var showsGrid = false
    var protectFavorites = true
    var error: String?
    private(set) var assets: PHFetchResult<PHAsset>?
    private var members: PHFetchResult<PHAsset>?
    private var last: Decision?
    private struct Decision {
        let asset: PHAsset
        let addedTo: String?
    }

    let media = MediaController()
    let bookmarks = Bookmarks()
    private let library = PHPhotoLibrary.shared()
    private let defaults = UserDefaults.standard
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var gate = ReviewGate()
    @ObservationIgnored private var needsRefresh = false

    var total: Int { assets?.count ?? 0 }
    var pendingCount: Int { members?.count ?? 0 }
    var isPendingView: Bool { pending != nil && selected?.id == pending?.localIdentifier }
    var isTemporaryView: Bool { temporary != nil && selected?.id == temporary?.localIdentifier }
    var temporaryCount: Int { savedMembers?.count ?? 0 }
    var isSaved: Bool { current.map { savedMembers?.contains($0) == true } ?? false }
    var isProtected: Bool { protectFavorites && (current?.isFavorite == true || isSaved) }
    var hasUndo: Bool { last != nil }
    var canOperate: Bool { authorized && pending != nil && !busy && error == nil && temporaryPrompt == nil }
    var canReview: Bool {
        canOperate && !showsGrid && media.visible && current.map { media.canReview($0) } == true
    }
    var canChangeMembership: Bool {
        canReview && (isPendingView || !isProtected)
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

    private func matchingAlbums(_ role: ManagedAlbum = .pending) -> [PHAssetCollection] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", role.title)
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options)
        return (0..<albums.count).map { albums.object(at: $0) }
    }

    // Re-fetch by exact name AND verify the locally bound identifier before every write.
    private func destination(_ id: String, role: ManagedAlbum = .pending) -> PHAssetCollection? {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return nil }
        let matches = matchingAlbums(role)
        guard matches.count == 1, let album = matches.first,
              role.accepts(title: album.localizedTitle,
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
        temporary = nil
        temporaryPrompt = nil
        savedMembers = nil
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
        if let id = defaults.string(forKey: "temporaryAlbumID"), let bound = destination(id, role: .temporary) {
            bindTemporary(bound)
        }
        if saved == temporary?.localIdentifier { openTemporary() }
        else if saved == album.localIdentifier { openPending(resume: true) }
        else { select(catalog.find(saved) ?? .all) }
    }

    func createPending() async {
        guard !busy, pending == nil, PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        candidates = matchingAlbums()
        guard candidates.isEmpty else { return }
        busy = true
        do {
            let id = try await create(.pending)
            busy = false
            guard let id, let album = destination(id) else { invalidDestination(); return }
            refreshAlbums()
            bind(album)
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    private func create(_ role: ManagedAlbum) async throws -> String? {
        var id: String?
        try await library.performChanges {
            id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: role.title)
                .placeholderForCreatedAssetCollection.localIdentifier
        }
        return id
    }

    private func bindTemporary(_ album: PHAssetCollection) {
        temporary = album
        savedMembers = PHAsset.fetchAssets(in: album, options: nil)
        defaults.set(album.localIdentifier, forKey: "temporaryAlbumID")
    }

    func openTemporary() {
        guard canOperate else { return }
        if let temporary {
            select(AlbumNode(id: temporary.localIdentifier, title: "临时收藏", collection: temporary))
        } else { promptTemporary(nil) }
    }

    func toggleTemporary(token: UUID) {
        guard token == media.generation, canReview, !isPendingView, let current else { return }
        if temporary == nil { promptTemporary(token); return }
        change(current, adding: !isSaved, token: token, role: .temporary)
    }

    private func promptTemporary(_ token: UUID?) {
        let matches = matchingAlbums(.temporary)
        guard matches.count <= 1 else { invalidTemporary(); return }
        temporaryPrompt = TemporaryPrompt(existingID: matches.first?.localIdentifier, token: token)
    }

    func confirmTemporary(_ prompt: TemporaryPrompt) async {
        temporaryPrompt = nil
        guard canOperate, temporary == nil, PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized,
              prompt.token == nil || (canReview && prompt.token == media.generation) else { return }
        busy = true
        do {
            var id = prompt.existingID
            if id == nil, matchingAlbums(.temporary).isEmpty { id = try await create(.temporary) }
            busy = false
            guard let id, let album = destination(id, role: .temporary) else { invalidTemporary(); return }
            bindTemporary(album)
            if needsRefresh { needsRefresh = false; reconcile() }
            if let token = prompt.token {
                // First use only adds. Never silently remove an existing iCloud membership.
                if !isSaved { toggleTemporary(token: token) }
            } else { openTemporary() }
        } catch {
            busy = false
            self.error = error.localizedDescription
        }
    }

    private func invalidTemporary() {
        if isTemporaryView {
            scan?.cancel()
            media.clear()
            selected = nil
            current = nil
            assets = nil
            showsGrid = false
            last = nil
        }
        temporary = nil
        savedMembers = nil
        defaults.removeObject(forKey: "temporaryAlbumID")
        refreshAlbums()
        error = "临时收藏相簿已变化、重名或不可编辑，请在「照片」中核对后重新绑定。"
    }

    func select(_ node: AlbumNode) {
        guard canOperate, node.children == nil, selected?.id != node.id else { return }
        if isPendingView { showsGrid = false }
        last = nil
        selected = node
        assets = node.fetchAssets()
        defaults.set(node.id, forKey: "lastSource")
        seek(savedStart())
    }

    func openPending(resume: Bool = false) {
        guard canOperate, let pending else { return }
        if !resume || pendingCount == 0 {
            showsGrid = true
            media.setVisible(false)
            media.clear()
        }
        select(AlbumNode(id: pending.localIdentifier, title: "待删除", collection: pending))
    }

    func openGrid() {
        guard canOperate, total > 0 || isPendingView else { return }
        showsGrid = true
        media.setVisible(false)
        media.clear()
    }

    func closeGrid(from preview: ThumbnailPreview? = nil) {
        showsGrid = false
        if let current, let assets, position > 0, position <= total {
            media.load(current, from: preview)
            updateNeighbors(assets, index: position - 1)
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

    private func currentIndex(of asset: PHAsset, in result: PHFetchResult<PHAsset>) -> Int {
        let hint = position - 1
        if hint >= 0, hint < result.count, result.object(at: hint).localIdentifier == asset.localIdentifier {
            return hint
        }
        return result.index(of: asset)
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

    private func eligible(_ asset: PHAsset) -> Bool {
        (asset.mediaType == .image || asset.mediaType == .video) && !isMarked(asset)
    }

    private func updateNeighbors(_ assets: PHFetchResult<PHAsset>, index: Int) {
        func neighbor(_ step: Int) -> PHAsset? {
            // A long run of skipped items must not stall the main thread on every turn.
            for offset in 1...48 {
                let i = index + offset * step
                guard i >= 0, i < assets.count else { break }
                let item = assets.object(at: i)
                if eligible(item) { return item }
            }
            return nil
        }
        media.neighbors(of: assets.object(at: index), before: neighbor(-1), after: neighbor(1))
    }

    // PhotoKit fetch results stay lazy. Yield between batches in long runs of already marked items.
    private func seek(_ start: Int, step: Int = 1) {
        scan?.cancel()
        scan = nil
        guard let assets else { return }
        let lower = max(0, step == 1 ? start : start - 47)
        let upper = min(total, step == 1 ? start + 48 : start + 1)
        let next = ReviewCursor.next(count: max(0, upper - lower), startingAt: start - lower, step: step) { offset in
            eligible(assets.object(at: lower + offset))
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
                updateNeighbors(assets, index: index)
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
        case .grid: openGrid()
        case .mark:
            guard !isPendingView, canChangeMembership, let current else { return }
            gate.loaded(current.localIdentifier)
            guard let id = gate.begin() else { return }
            change(current, adding: true, token: token, gateID: id)
        case .keep:
            guard let current else { return }
            if !isPendingView { last = Decision(asset: current, addedTo: nil) }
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

    private func change(_ asset: PHAsset, adding: Bool, token: UUID, gateID: String? = nil,
                        role: ManagedAlbum = .pending) {
        guard let albumID = (role == .pending ? pending : temporary)?.localIdentifier else { return }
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
            guard let album = destination(albumID, role: role) else {
                if role == .pending { invalidDestination() } else { invalidTemporary() }
                return
            }
            let id = asset.localIdentifier
            guard let fresh = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
                  (!(adding || isPendingView || role == .temporary) || fresh.modificationDate == asset.modificationDate),
                  !(role == .pending && adding && protectFavorites && fresh.isFavorite),
                  PHAsset.fetchAssets(in: album, options: nil).contains(fresh) != adding else {
                needsRefresh = true
                error = "照片或标记已变化，请核对当前状态。"
                return
            }
            if role == .pending && adding && protectFavorites, let temporary {
                guard let protected = destination(temporary.localIdentifier, role: .temporary) else {
                    invalidTemporary()
                    return
                }
                if PHAsset.fetchAssets(in: protected, options: nil).contains(fresh) {
                    needsRefresh = true
                    error = "这张已加入临时收藏，标记已取消。"
                    return
                }
            }
            do {
                try await library.performChanges {
                    let request = PHAssetCollectionChangeRequest(for: album)
                    if adding { request?.addAssets([fresh] as NSArray) }
                    else { request?.removeAssets([fresh] as NSArray) }
                }
                guard token == media.generation, (role == .pending ? pending : temporary)?.localIdentifier == albumID,
                      let latest = destination(albumID, role: role) else {
                    if role == .pending { invalidDestination() } else { invalidTemporary() }
                    return
                }
                let verified = PHAsset.fetchAssets(in: latest, options: nil)
                guard verified.contains(fresh) == adding else {
                    error = "无法确认相簿变更，请检查「照片」中的标记。"
                    return
                }
                if role == .temporary {
                    savedMembers = verified
                    if isTemporaryView, let selected {
                        last = nil
                        assets = selected.fetchAssets()
                        seek(max(0, min(position - 1, total - 1)))
                    }
                    return
                }
                members = verified
                last = adding ? Decision(asset: fresh, addedTo: albumID) : nil
                if isPendingView, let selected {
                    assets = selected.fetchAssets()
                    if total == 0 { showsGrid = true }
                    seek(max(0, min(position - 1, total - 1)))
                } else if let assets {
                    let anchor = currentIndex(of: fresh, in: assets)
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
                temporary.flatMap({ change.changeDetails(for: $0) }) != nil ||
                savedMembers.flatMap({ change.changeDetails(for: $0) }) != nil ||
                members.flatMap({ change.changeDetails(for: $0) }) != nil ||
                selected?.collection.flatMap({ change.changeDetails(for: $0) }) != nil else { return }
        if busy { needsRefresh = true; return }
        reconcile(source: changed?.fetchResultAfterChanges ?? assets)
    }

    private func reconcile(source updated: PHFetchResult<PHAsset>? = nil) {
        guard let pending, let selected else { return }
        guard let album = destination(pending.localIdentifier) else { invalidDestination(); return }
        if let temporary {
            guard let latest = destination(temporary.localIdentifier, role: .temporary) else { invalidTemporary(); return }
            savedMembers = PHAsset.fetchAssets(in: latest, options: nil)
        }
        // The bound collection remains the same after a membership-only change.
        // Keep the navigation tree's observed identity stable.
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
        let index = currentIndex(of: current, in: result)
        if index == NSNotFound { seek(max(0, position - 1)) }
        else if !isPendingView && members?.contains(current) == true { seek(index + 1) }
        else {
            let fresh = result.object(at: index)
            if current.modificationDate != fresh.modificationDate { seek(index) }
            else {
                position = index + 1
                self.current = fresh
                if !showsGrid { updateNeighbors(result, index: index) }
                save(fresh, index: index, completed: false)
            }
        }
    }
}


// All grid writes are explicit cancellations, never additions. Only identities
// chosen from rendered previews are accepted. An unrelated new member stays put.
extension LibraryModel {
    func restoreBatch(_ keys: Set<PreviewKey>, source: String, token: UUID) {
        guard canOperate, isPendingView, showsGrid, !keys.isEmpty,
              source == pending?.localIdentifier, token == media.generation else { return }
        busy = true
        Task {
            defer {
                busy = false
                needsRefresh = false
                reconcile()
            }
            guard token == media.generation, showsGrid, let album = destination(source) else { return }
            let selection = PHAsset.fetchAssets(withLocalIdentifiers: keys.map(\.identifier), options: nil)
            let snapshot = PHAsset.fetchAssets(in: album, options: nil)
            guard selection.count == keys.count,
                  (0..<selection.count).allSatisfy({ index in
                      let asset = selection.object(at: index)
                      return keys.contains(PreviewKey(asset)) && snapshot.contains(asset)
                  }) else {
                error = "所选项目已变化，未取消标记。请重新核对。"
                return
            }
            do {
                try await library.performChanges {
                    PHAssetCollectionChangeRequest(for: album)?.removeAssets(selection)
                }
                guard token == media.generation, let latest = destination(source) else {
                    error = "相簿已变化，请在「照片」中核对标记。"
                    return
                }
                let verified = PHAsset.fetchAssets(in: latest, options: nil)
                if (0..<selection.count).contains(where: { verified.contains(selection.object(at: $0)) }) {
                    error = "部分项目仍在待删除相簿，请核对。"
                }
                last = nil
            } catch { self.error = error.localizedDescription }
        }
    }
}
