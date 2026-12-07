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
    private(set) var endUpdate: EndUpdate = .unchanged
    private let completionCheck = CompletionCheck()
    @ObservationIgnored private var checkpointTask: Task<Void, Never>?
    @ObservationIgnored private var comparisonTask: Task<Void, Never>?
    private(set) var showsGrid = false
    let preferences = ReviewPreferences()
    let hold = HeldMarker()
    var protectFavorites: Bool {
        get { preferences.protectFavorites }
        set { hold.cancel(); preferences.protectFavorites = newValue }
    }
    var error: String?
    private(set) var assets: PHFetchResult<PHAsset>?
    private var members: PHFetchResult<PHAsset>?
    private var history: [Decision] = []
    var undoCount: Int { history.count }
    private struct Decision {
        let asset: PHAsset
        let addedTo: String?
    }

    let media = MediaController()
    let bookmarks = Bookmarks()
    private let membership = AlbumMembership()
    private let library = PHPhotoLibrary.shared()
    private let defaults = UserDefaults.standard
    @ObservationIgnored private var observing = false
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var gate = ReviewGate()
    @ObservationIgnored private var needsRefresh = false
    @ObservationIgnored private var checkUndoMembers = false

    var total: Int { assets?.count ?? 0 }
    var pendingCount: Int { members?.count ?? 0 }
    var isPendingView: Bool { pending != nil && selected?.id == pending?.localIdentifier }
    var isTemporaryView: Bool { temporary != nil && selected?.id == temporary?.localIdentifier }
    var temporaryCount: Int { savedMembers?.count ?? 0 }
    var isSaved: Bool { current.map { savedMembers?.contains($0) == true } ?? false }
    var isProtected: Bool { protectFavorites && (current?.isFavorite == true || isSaved) }
    var hasUndo: Bool { !history.isEmpty }
    #if os(iOS)
    var phoneTransition: UUID?
    #endif
    private(set) var undoArrival: UUID?
    var canOperate: Bool { authorized && pending != nil && !busy && error == nil && temporaryPrompt == nil }

    // A settling page still shows the old pixels. Ignore actions without dimming the whole toolbar.
    private var acceptsReviewInput: Bool {
        #if os(iOS)
        return phoneTransition == nil
        #else
        return true
        #endif
    }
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
        if !busy, let id = defaults.string(forKey: "pendingAlbumID"), let album = AlbumMembership.destination(id) {
            bind(album)
        }
    }

    func refreshAlbums() {
        candidates = AlbumMembership.matchingAlbums()
        catalog = AlbumCatalog.load()
    }

    private func resetBinding() {
        hold.cancel()
        scan?.cancel()
        comparisonTask?.cancel()
        checkpointTask?.cancel()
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
        history.removeAll()
        gate = ReviewGate()
        checkUndoMembers = false
    }

    private func invalidDestination() {
        resetBinding()
        defaults.removeObject(forKey: "pendingAlbumID")
        refreshAccess()
        error = "待删除相簿已变化、重名或不可编辑。请在「照片」中核对后重新绑定。"
    }

    func bind(_ candidate: PHAssetCollection) {
        guard !busy, let album = AlbumMembership.destination(candidate.localIdentifier) else { invalidDestination(); return }
        pending = album
        members = PHAsset.fetchAssets(in: album, options: nil)
        defaults.set(album.localIdentifier, forKey: "pendingAlbumID")
        let saved = defaults.string(forKey: "lastSource") ?? "all"
        if let id = defaults.string(forKey: "temporaryAlbumID"), let bound = AlbumMembership.destination(id, role: .temporary) {
            bindTemporary(bound)
        }
        if saved == temporary?.localIdentifier { openTemporary() }
        else if saved == album.localIdentifier { openPending(resume: true) }
        else { select(catalog.find(saved) ?? .all) }
    }

    func createPending() async {
        guard !busy, pending == nil, PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return }
        candidates = AlbumMembership.matchingAlbums()
        guard candidates.isEmpty else { return }
        busy = true
        do {
            let id = try await create(.pending)
            busy = false
            guard let id, let album = AlbumMembership.destination(id) else { invalidDestination(); return }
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
        hold.cancel()
        guard acceptsReviewInput, token == media.generation, canReview, !isPendingView, let current else { return }
        if temporary == nil { promptTemporary(token); return }
        change(current, adding: !isSaved, token: token, role: .temporary)
    }

    private func promptTemporary(_ token: UUID?) {
        let matches = AlbumMembership.matchingAlbums(.temporary)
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
            if id == nil, AlbumMembership.matchingAlbums(.temporary).isEmpty { id = try await create(.temporary) }
            busy = false
            guard let id, let album = AlbumMembership.destination(id, role: .temporary) else { invalidTemporary(); return }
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
            history.removeAll()
        }
        temporary = nil
        savedMembers = nil
        defaults.removeObject(forKey: "temporaryAlbumID")
        refreshAlbums()
        error = "临时收藏相簿已变化、重名或不可编辑，请在「照片」中核对后重新绑定。"
    }

    func select(_ node: AlbumNode) {
        hold.cancel()
        guard canOperate, node.children == nil, selected?.id != node.id else { return }
        if isPendingView { showsGrid = false }
        history.removeAll()
        selected = node
        assets = node.fetchAssets()
        defaults.set(node.id, forKey: "lastSource")
        comparisonTask?.cancel()
        if let bookmark = bookmarks[node.id], bookmark.completed, let assets {
            scan?.cancel()
            media.clear()
            gate.show(nil)
            current = nil
            position = total
            finished = true
            compareCompletion(for: node.id, assets: assets)
        } else { seek(savedStart()) }
    }

    func openPending(resume: Bool = false) {
        hold.cancel()
        guard canOperate, let pending else { return }
        if !resume || pendingCount == 0 {
            showsGrid = true
            media.setVisible(false)
            media.clear()
        }
        select(AlbumNode(id: pending.localIdentifier, title: "待删除", collection: pending))
    }

    func openGrid() {
        hold.cancel()
        guard canOperate, total > 0 || isPendingView else { return }
        showsGrid = true
        media.setVisible(false)
        media.clear()
    }

    func closeGrid(from preview: ThumbnailPreview? = nil) {
        guard canOperate, showsGrid else { return }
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

    private static let scanBatch = 48

    private func updateNeighbors(_ assets: PHFetchResult<PHAsset>, index: Int) {
        func neighbor(_ step: Int) -> PHAsset? {
            // A long run of skipped items must not stall the main thread on every turn.
            for offset in 1...Self.scanBatch {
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
        let lower = max(0, step == 1 ? start : start - (Self.scanBatch - 1))
        let upper = min(total, step == 1 ? start + Self.scanBatch : start + 1)
        let next = ReviewCursor.next(count: max(0, upper - lower), startingAt: start - lower, step: step) { offset in
            eligible(assets.object(at: lower + offset))
        }
        if let next {
            comparisonTask?.cancel()
            endUpdate = .unchanged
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
            endUpdate = .unchanged
            if let source = selected?.id, let anchor = assets.lastObject {
                captureCompletion(source: source, anchor: anchor, assets: assets)
            }
        }
    }

    private func captureCompletion(source: String, anchor: PHAsset, assets: PHFetchResult<PHAsset>) {
        comparisonTask?.cancel()
        checkpointTask?.cancel()
        let marker = Bookmark(id: anchor.localIdentifier, index: assets.count - 1, completed: true, finishedAt: Date())
        bookmarks.save(marker, in: source)
        checkpointTask = Task(priority: .utility) { [weak self, completionCheck] in
            guard let blocks = try? await completionCheck.capture(assets), !Task.isCancelled,
                  let self, bookmarks[source] == marker else { return }
            bookmarks.save(Bookmark(id: marker.id, index: marker.index, completed: true,
                                    finishedAt: marker.finishedAt, blocks: blocks), in: source)
        }
    }

    private func compareCompletion(for source: String, assets: PHFetchResult<PHAsset>) {
        comparisonTask?.cancel()
        endUpdate = .checking
        let checkpoint = checkpointTask
        comparisonTask = Task(priority: .utility) { [weak self, completionCheck] in
            await checkpoint?.value
            guard !Task.isCancelled, let marker = self?.bookmarks[source], marker.completed else { return }
            let result = try? await completionCheck.compare(marker, with: assets)
            guard !Task.isCancelled, let self, selected?.id == source, finished else { return }
            endUpdate = result ?? .legacy(after: nil)
        }
    }

    func resumeChanges() {
        guard canOperate, finished, let start = endUpdate.start else { return }
        seek(start)
    }

    func restart() {
        hold.cancel()
        guard canOperate else { return }
        history.removeAll()
        seek(0)
    }

    func perform(_ action: ReviewAction, token: UUID) {
        hold.cancel()
        guard acceptsReviewInput, canOperate, !showsGrid, media.visible, token == media.generation else { return }
        switch action {
        case .grid: openGrid()
        case .mark:
            _ = mark(token: token)
        case .keep:
            guard let current else { return }
            if !isPendingView { record(current, addedTo: nil) }
            seek(position)
        case .next:
            if current != nil { seek(position) }
        case .previous:
            guard finished || current != nil else { return }
            seek(finished ? total - 1 : position - 2, step: -1)
        case .undo:
            guard let last = history.last else { return }
            if let albumID = last.addedTo {
                guard pending?.localIdentifier == albumID else { return }
                change(last.asset, adding: false, token: token, undoing: true)
            } else {
                history.removeLast()
                let i = assets?.index(of: last.asset) ?? NSNotFound
                if i != NSNotFound { seek(i); undoArrival = media.generation }
            }
        }
    }

    private func record(_ asset: PHAsset, addedTo album: String?) {
        if history.count == 20 { history.removeFirst() }
        history.append(Decision(asset: asset, addedTo: album))
    }

    func mark(token: UUID, holdID: UUID? = nil, completion: ((Bool) -> Void)? = nil) -> Bool {
        guard acceptsReviewInput, token == media.generation, !isPendingView, canChangeMembership, let current else { return false }
        gate.loaded(current.localIdentifier)
        guard let id = gate.begin() else { return false }
        change(current, adding: true, token: token, gateID: id, holdID: holdID, completion: completion)
        return true
    }

    func removeCurrent(token: UUID) {
        hold.cancel()
        guard acceptsReviewInput, token == media.generation, isPendingView, canChangeMembership, let current else { return }
        change(current, adding: false, token: token)
    }

    private func change(_ asset: PHAsset, adding: Bool, token: UUID, gateID: String? = nil,
                        role: ManagedAlbum = .pending, undoing: Bool = false, holdID: UUID? = nil,
                        completion: ((Bool) -> Void)? = nil) {
        guard let albumID = (role == .pending ? pending : temporary)?.localIdentifier else { return }
        // Lock synchronously, before yielding to PhotoKit or another key event.
        busy = true
        scan?.cancel()
        scan = nil
        Task {
            var verifiedTurn: UUID?
            var nextForHold: UUID?
            defer {
                busy = false
                if let gateID { gate.finish(gateID) }
                if needsRefresh { needsRefresh = false; reconcile() }
                completion?(verifiedTurn == media.generation)
                if let holdID { hold.afterWrite(id: holdID, next: nextForHold, on: self) }
            }
            guard media.visible, token == media.generation else { return }
            let checksRevision = adding || isPendingView || role == .temporary
            let protects = adding && role == .pending && protectFavorites
            do {
                let (album, fresh) = try await membership.prepare(asset, albumID: albumID, role: role,
                    adding: adding, checkRevision: checksRevision, protectFavorites: protects,
                    temporaryID: protects ? temporary?.localIdentifier : nil)
                // Check the UI generation again after the off-main preflight and before submission.
                guard media.visible, media.generation == token, authorized,
                      holdID == nil || (hold.id == holdID && preferences.repeatEnabled),
                      (role == .pending ? pending : temporary)?.localIdentifier == albumID else { return }
                try await library.performChanges {
                    let request = PHAssetCollectionChangeRequest(for: album)
                    if adding { request?.addAssets([fresh] as NSArray) }
                    else { request?.removeAssets([fresh] as NSArray) }
                }
                let verified = try await membership.verify(fresh, albumID: albumID, role: role, adding: adding)
                guard token == media.generation,
                      (role == .pending ? pending : temporary)?.localIdentifier == albumID else {
                    needsRefresh = true
                    return
                }
                if role == .temporary {
                    savedMembers = verified
                    if isTemporaryView, let selected {
                        history.removeAll()
                        assets = selected.fetchAssets()
                        seek(max(0, min(position - 1, total - 1)))
                    }
                    return
                }
                members = verified
                if adding { record(fresh, addedTo: albumID) }
                else if undoing {
                    if history.last?.asset.localIdentifier == fresh.localIdentifier { history.removeLast() }
                }
                else { history.removeAll() }
                if isPendingView, let selected {
                    assets = selected.fetchAssets()
                    if total == 0 { showsGrid = true }
                    seek(max(0, min(position - 1, total - 1)))
                } else if let assets {
                    let anchor = currentIndex(of: fresh, in: assets)
                    if anchor != NSNotFound {
                        seek(anchor + (adding ? 1 : 0))
                        if adding, media.generation != token { verifiedTurn = media.generation }
                        if undoing { undoArrival = media.generation }
                        if adding, current != nil, media.generation != token { nextForHold = media.generation }
                    }
                }
            } catch MembershipProblem.destination(let invalidRole) {
                if invalidRole == .pending { invalidDestination() } else { invalidTemporary() }
            } catch {
                needsRefresh = true
                if undoing { checkUndoMembers = true }
                self.error = error.localizedDescription
            }
        }
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in self?.apply(changeInstance) }
    }

    private func apply(_ change: PHChange) {
        refreshAccess()
        guard authorized, let pending else { return }
        let changed = assets.flatMap { change.changeDetails(for: $0) }
        let memberChange = members.flatMap { change.changeDetails(for: $0) }
        if let memberChange, !memberChange.hasIncrementalChanges || memberChange.removedIndexes?.isEmpty == false {
            checkUndoMembers = true
        }
        guard changed != nil || change.changeDetails(for: pending) != nil ||
                temporary.flatMap({ change.changeDetails(for: $0) }) != nil ||
                savedMembers.flatMap({ change.changeDetails(for: $0) }) != nil ||
                memberChange != nil ||
                selected?.collection.flatMap({ change.changeDetails(for: $0) }) != nil else { return }
        if busy { needsRefresh = true; return }
        reconcile(source: changed?.fetchResultAfterChanges ?? assets)
    }

    private func reconcile(source updated: PHFetchResult<PHAsset>? = nil) {
        guard let pending, let selected else { return }
        guard let album = AlbumMembership.destination(pending.localIdentifier) else { invalidDestination(); return }
        if let temporary {
            guard let latest = AlbumMembership.destination(temporary.localIdentifier, role: .temporary) else { invalidTemporary(); return }
            savedMembers = PHAsset.fetchAssets(in: latest, options: nil)
        }
        // The bound collection remains the same after a membership-only change.
        // Keep the navigation tree's observed identity stable.
        members = PHAsset.fetchAssets(in: album, options: nil)
        // An external unmark invalidates that decision, not the other nineteen.
        if checkUndoMembers {
            checkUndoMembers = false
            let retained = history.filter { $0.addedTo == nil || members?.contains($0.asset) == true }
            if retained.count != history.count { history = retained }
        }
        if let source = selected.collection,
           PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [source.localIdentifier], options: nil).count == 0 {
            refreshAlbums()
            media.clear()
            current = nil
            self.selected = nil
            history.removeAll()
            scan?.cancel()
            error = "原相簿已不可用，请重新选择。"
            return
        }
        let result = updated ?? selected.fetchAssets()
        assets = result
        guard let current else {
            if finished, bookmarks[selected.id]?.completed == true {
                position = total
                compareCompletion(for: selected.id, assets: result)
            } else { seek(savedStart()) }
            return
        }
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
            guard token == media.generation, showsGrid, let album = AlbumMembership.destination(source) else { return }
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
                guard token == media.generation, let latest = AlbumMembership.destination(source) else {
                    error = "相簿已变化，请在「照片」中核对标记。"
                    return
                }
                let verified = PHAsset.fetchAssets(in: latest, options: nil)
                if (0..<selection.count).contains(where: { verified.contains(selection.object(at: $0)) }) {
                    error = "部分项目仍在待删除相簿，请核对。"
                }
                history.removeAll()
            } catch { self.error = error.localizedDescription }
        }
    }
}
