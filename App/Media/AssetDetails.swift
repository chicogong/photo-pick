import Photos
import SwiftUI

struct AssetDetails {
    let filename: String?
    let size: String?

    // Original photo/video resources only, including the motion part of Live Photos
    // and RAW+JPEG alternatives. Exclude edits, adjustment data and thumbnails.
    nonisolated static func read(_ asset: PHAsset) -> AssetDetails {
        let originals = PHAssetResource.assetResources(for: asset).filter {
            [.photo, .video, .pairedVideo, .alternatePhoto].contains($0.type)
        }
        let primary = originals.first { $0.type == .photo || $0.type == .video }
        #if compiler(>=6.4) && !LEGACY_PHOTOS_SDK
        if #available(iOS 27, macOS 27, *) {
            let sizes = originals.compactMap(\.dataSize)
            let complete = primary != nil && sizes.count == originals.count && sizes.allSatisfy { $0 > 0 }
            let bytes = sizes.reduce(Int64(0)) { $0 + Int64($1) }
            return AssetDetails(filename: primary?.filename,
                size: complete ? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : nil)
        }
        #endif
        return AssetDetails(filename: primary?.originalFilename, size: nil)
    }
}

@MainActor struct AssetInfoBar: View {
    let asset: PHAsset
    @State private var details: AssetDetails?
    @State private var showing = false

    private var dimensions: String { "\(asset.pixelWidth) × \(asset.pixelHeight)" }
    private var duration: String? {
        guard asset.mediaType == .video, asset.duration.isFinite else { return nil }
        let seconds = Int(asset.duration.rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    private var size: String { details?.size ?? (details == nil ? "…" : "大小未知") }

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                Text(dimensions)
                if let duration { Text(duration) }
                Text(size).fontWeight(.semibold)
            }
            .font(.caption).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(.secondary).frame(minHeight: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("asset-info")
        .help("查看文件名、拍摄日期、像素尺寸及原始资源大小")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 10) {
                Text(details?.filename ?? "项目信息").font(.headline).lineLimit(3)
                if let date = asset.creationDate { Text(date.formatted(date: .long, time: .shortened)) }
                LabeledContent("像素尺寸", value: dimensions)
                if let duration { LabeledContent("视频时长", value: duration) }
                LabeledContent("原始资源", value: size)
                Text(details?.size == nil
                     ? "系统未提供完整大小。PhotoPick 不会为了计算大小下载原件。"
                     : "包括实况视频或配套原图，不含编辑副本。实际可释放空间可能不同。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("完成") { showing = false }.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.subheadline).frame(width: 255).padding(18)
            .presentationCompactAdaptation(.popover)
        }
        .task {
            // Avoid a metadata lookup per skipped frame during rapid navigation.
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let result = await Task.detached(priority: .utility) { [asset] in AssetDetails.read(asset) }.value
            if !Task.isCancelled { details = result }
        }
    }
}
