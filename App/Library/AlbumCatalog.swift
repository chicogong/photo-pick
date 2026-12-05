import Photos

struct AlbumNode: Identifiable {
    let id: String
    let title: String
    var icon = "rectangle.stack"
    var collection: PHAssetCollection?
    var children: [AlbumNode]?

    static let all = AlbumNode(id: "all", title: "全部照片", icon: "photo.stack")

    func fetchAssets() -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        if let collection { return PHAsset.fetchAssets(in: collection, options: options) }
        if id == "videos" {
            options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        } else if id == "screenshots" {
            options.predicate = NSPredicate(format: "(mediaSubtypes & %d) != 0", Int(PHAssetMediaSubtype.photoScreenshot.rawValue))
        } else {
            precondition(id == Self.all.id)
        }
        return PHAsset.fetchAssets(with: options)
    }
}

struct AlbumCatalog {
    var types: [AlbumNode] = []
    var folders: [AlbumNode] = []

    // Preserve earlier cursor keys. Never infer a smart album from a localized title.
    static func load() -> Self {
        var types = [
            AlbumNode(id: "videos", title: "视频", icon: "video"),
            AlbumNode(id: "screenshots", title: "截屏", icon: "viewfinder")
        ]
        let supported: [(PHAssetCollectionSubtype, String, String, String)] = [
            (.smartAlbumLivePhotos, "live", "实况照片", "livephoto"),
            (.smartAlbumSelfPortraits, "selfies", "自拍", "camera.rotate"),
            (.smartAlbumDepthEffect, "portrait", "人像", "person.crop.rectangle"),
            (.smartAlbumCinematic, "cinematic", "电影效果", "video.badge.ellipsis"),
            (.smartAlbumRecentlyAdded, "recent", "最近添加", "clock")
        ]
        let result = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .any, options: nil)
        for (subtype, key, title, icon) in supported {
            for i in 0..<result.count {
                let album = result.object(at: i)
                if album.assetCollectionSubtype == subtype {
                    types.append(AlbumNode(id: "smart." + key, title: title, icon: icon, collection: album))
                    break
                }
            }
        }
        return Self(types: types, folders: tree(PHCollectionList.fetchTopLevelUserCollections(with: nil)))
    }

    private static func tree(_ result: PHFetchResult<PHCollection>) -> [AlbumNode] {
        (0..<result.count).compactMap { i in
            let item = result.object(at: i)
            if let folder = item as? PHCollectionList {
                return AlbumNode(id: folder.localIdentifier, title: folder.localizedTitle ?? "文件夹", icon: "folder",
                                 children: tree(PHCollection.fetchCollections(in: folder, options: nil)))
            }
            guard let album = item as? PHAssetCollection, album.assetCollectionSubtype == .albumRegular,
                  album.localizedTitle != ManagedAlbum.pending.title,
                  album.localizedTitle != ManagedAlbum.temporary.title else { return nil }
            return AlbumNode(id: album.localIdentifier, title: album.localizedTitle ?? "相簿", collection: album)
        }
    }

    func find(_ id: String) -> AlbumNode? {
        func search(_ nodes: [AlbumNode]) -> AlbumNode? {
            for node in nodes {
                if node.id == id { return node }
                if let children = node.children, let match = search(children) { return match }
            }
            return nil
        }
        return types.first { $0.id == id } ?? search(folders)
    }
}
