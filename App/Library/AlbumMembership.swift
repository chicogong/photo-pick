import Photos

enum MembershipProblem: LocalizedError {
    case destination(ManagedAlbum)
    case stale
    case protected
    case verification

    var errorDescription: String? {
        switch self {
        case .destination: return "专用相簿已变化，请重新绑定。"
        case .stale: return "照片或标记已变化，请核对当前状态。"
        case .protected: return "这张已受收藏保护，标记已取消。"
        case .verification: return "无法确认相簿变更，请检查「照片」中的标记。"
        }
    }
}

/// Run synchronous PhotoKit queries for a single review decision off the UI actor.
actor AlbumMembership {
    nonisolated static func matchingAlbums(_ role: ManagedAlbum = .pending) -> [PHAssetCollection] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", role.title)
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options)
        return (0..<albums.count).map { albums.object(at: $0) }
    }

    // Re-fetch by exact name AND verify the locally bound identifier before every write.
    nonisolated static func destination(_ id: String, role: ManagedAlbum = .pending) -> PHAssetCollection? {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { return nil }
        let matches = matchingAlbums(role)
        guard matches.count == 1, let album = matches.first,
              role.accepts(title: album.localizedTitle,
                  regular: album.assetCollectionType == .album && album.assetCollectionSubtype == .albumRegular,
                  editable: album.canPerform(.addContent) && album.canPerform(.removeContent),
                  id: album.localIdentifier, boundID: id) else { return nil }
        return album
    }

    func prepare(_ asset: PHAsset, albumID: String, role: ManagedAlbum, adding: Bool,
                 checkRevision: Bool, protectFavorites: Bool,
                 temporaryID: String?) throws -> (PHAssetCollection, PHAsset) {
        guard let album = Self.destination(albumID, role: role) else { throw MembershipProblem.destination(role) }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: [asset.localIdentifier], options: nil)
        guard let fresh = result.firstObject,
              !checkRevision || fresh.modificationDate == asset.modificationDate,
              PHAsset.fetchAssets(in: album, options: nil).contains(fresh) != adding else {
            throw MembershipProblem.stale
        }
        if protectFavorites && fresh.isFavorite { throw MembershipProblem.protected }
        if let temporaryID {
            guard let saved = Self.destination(temporaryID, role: .temporary) else {
                throw MembershipProblem.destination(.temporary)
            }
            if PHAsset.fetchAssets(in: saved, options: nil).contains(fresh) { throw MembershipProblem.protected }
        }
        return (album, fresh)
    }

    func verify(_ asset: PHAsset, albumID: String, role: ManagedAlbum, adding: Bool) throws -> PHFetchResult<PHAsset> {
        guard let album = Self.destination(albumID, role: role) else { throw MembershipProblem.destination(role) }
        let members = PHAsset.fetchAssets(in: album, options: nil)
        guard members.contains(asset) == adding else { throw MembershipProblem.verification }
        return members
    }
}
