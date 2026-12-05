// Compiled separately from the app. Local types replace PhotoKit access so this
// probe can exercise the actual SwiftUI grid without opening a photo library.
import SwiftUI
import Photos

private(set) var visited: Set<Int> = []
private(set) var requested: Set<Int> = []
let accent = Color.indigo

struct PHAsset {
    let index: Int
    var localIdentifier: String { String(index) }
    let mediaType = PHAssetMediaType.image
    let isFavorite = false
    let creationDate: Date? = nil
    let modificationDate: Date? = nil
}

struct PHFetchResult<Element> {
    let count: Int
    func object(at index: Int) -> PHAsset {
        precondition((0..<count).contains(index))
        visited.insert(index)
        return PHAsset(index: index)
    }
}

struct PreviewKey: Hashable {
    let identifier: String
    init(_ asset: PHAsset) { identifier = asset.localIdentifier }
}

@MainActor final class ThumbnailPreview: ObservableObject {
    let image: NSImage? = nil
    let key: PreviewKey? = nil
    let cloud = false
    func load(_ asset: PHAsset) { requested.insert(asset.index) }
    func cancel() {}
}

@MainActor final class LibraryModel: ObservableObject {
    let position = 90_001
    let current: PHAsset? = PHAsset(index: 90_000)
    let busy = false, finished = false, isPendingView = false
    let generation = UUID()
    var media: LibraryModel { self }
    var error: String?
    func restart() {}
    func isMarked(_ asset: PHAsset) -> Bool { false }
    func jump(to asset: PHAsset, in source: String) -> Bool { false }
    func closeGrid(from: ThumbnailPreview) {}
    func restoreBatch(_ keys: Set<PreviewKey>, source: String, token: UUID) {}
}

@main @MainActor struct Probe {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()
        let win = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 860, height: 630),
                           styleMask: .titled, backing: .buffered, defer: false)
        let model = LibraryModel()
        let start = ProcessInfo.processInfo.systemUptime
        win.contentView = NSHostingView(rootView: ThumbnailGrid(model: model, assets: PHFetchResult(count: 100_000),
                                                                  source: "test", close: {}))
        win.orderBack(nil)
        while ProcessInfo.processInfo.systemUptime - start < 3, !requested.contains(90_000) {
            if let event = app.nextEvent(matching: .any, until: Date().addingTimeInterval(0.02),
                                         inMode: .default, dequeue: true) { app.sendEvent(event) }
            app.updateWindows()
        }
        let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
        win.orderOut(nil)
        print("Indexes accessed: \(visited.count), preview loads: \(requested.count), elapsed: \(ms)ms")
        exit(requested.contains(90_000) && requested.count < 300 && visited.count < 500 ? 0 : 1)
    }
}
