// Compiled separately from the app. Local types replace PhotoKit access so this
// probe can exercise the actual SwiftUI grid without opening a photo library.
import SwiftUI
import Photos

private(set) var visited: Set<Int> = []
private(set) var requested: Set<Int> = []
@MainActor private var liveImages = 0
@MainActor private var peakImages = 0
private let stress = ProcessInfo.processInfo.environment["PHOTOPICK_GRID_STRESS"] == "1"

private func footprint() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    precondition(status == KERN_SUCCESS)
    return info.phys_footprint
}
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
    @Published private(set) var image: NSImage?
    let key: PreviewKey? = nil
    let cloud = false
    func load(_ asset: PHAsset) {
        requested.insert(asset.index)
        guard stress, image == nil else { return }
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 256,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 1024, bitsPerPixel: 32)!
        memset(bitmap.bitmapData!, Int32(1 + asset.index % 254), 256 * 1024)
        let preview = NSImage(size: NSSize(width: 256, height: 256))
        preview.addRepresentation(bitmap)
        image = preview
        liveImages += 1
        peakImages = max(peakImages, liveImages)
    }
    func cancel() {
        if image != nil { image = nil; liveImages -= 1 }
    }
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
        print("Indexes accessed: \(visited.count), preview loads: \(requested.count), elapsed: \(ms)ms")
        guard requested.contains(90_000), requested.count < 300, visited.count < 500 else { exit(1) }
        if stress {
            var marks: [UInt64] = []
            for cycle in 1...20 {
                autoreleasepool {
                    win.contentView = NSView()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.04))
                    guard liveImages == 0 else { fatalError("Grid retained previews after closing") }
                    requested.removeAll()
                    win.contentView = NSHostingView(rootView: ThumbnailGrid(model: model,
                        assets: PHFetchResult(count: 100_000), source: "test", close: {}))
                    let deadline = Date().addingTimeInterval(3)
                    while !requested.contains(90_000), Date() < deadline {
                        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                        app.updateWindows()
                    }
                    precondition(requested.contains(90_000))
                }
                if [5, 10, 15, 20].contains(cycle) { marks.append(footprint()) }
            }
            print("Peak live 256px images: \(peakImages); footprint at cycles 5/10/15/20: \(marks)")
        }
        win.orderOut(nil)
    }
}
