import SwiftUI
import Photos

@MainActor struct ThumbnailGrid: View {
    let model: LibraryModel
    let assets: PHFetchResult<PHAsset>
    let source: String
    let close: () -> Void
    @State private var choosing = false
    @State private var checked: Set<PreviewKey> = []
    @State private var selectionToken: UUID?
    @State private var confirming = false
    @State private var firstVisible = 1
    @State private var jump: GridJump?

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width - 12)
            let rows = GridRows(count: assets.count, columns: Int((width + 3) / 99))
            let edge = (width + 3) / CGFloat(rows.columns) - 3
            VStack(spacing: 0) {
                if model.isPendingView { reviewBar }
                HStack(spacing: 12) {
                    Text("共 \(assets.count.formatted()) 项").font(.subheadline.weight(.medium))
                    if assets.count > 0 {
                        GridLocator(total: assets.count, current: model.position,
                                    visible: min(assets.count, firstVisible)) {
                            jump = GridJump(index: $0 - 1)
                        }
                    }
                    Spacer(minLength: 0)
                    if !choosing && (assets.count > 0 || !model.isPendingView) {
                        Button(model.isPendingView ? "逐张复核" : "返回浏览") {
                            if model.isPendingView && model.finished { model.restart() }
                            close()
                        }.keyboardShortcut(.cancelAction)
                            .accessibilityIdentifier("close-grid").help("关闭网格，返回上次浏览的位置")
                    }
                }.padding(.horizontal, 14).padding(.vertical, 10)
                if assets.count == 0 {
                    ContentUnavailableView(model.isPendingView ? "没有待删除项目" : "相簿为空", systemImage: "photo.stack")
                } else {
                    ContinuousGrid(model: model, assets: assets, source: source, rows: rows, edge: edge,
                                   choosing: choosing, checked: $checked, jump: jump, firstVisible: $firstVisible)
                }
            }.disabled(model.busy)
        }
        .onChange(of: model.media.generation) { _, _ in
            if choosing { confirming = false; endSelection() }
        }
        .alert("保留所选的 \(checked.count) 项？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("取消待删除标记") {
                if let selectionToken { model.restoreBatch(checked, source: source, token: selectionToken) }
                endSelection()
            }
        } message: {
            Text("只把这些项目移出「PhotoPick · 待删除」。图库中的原件和其他相簿不变。")
        }
    }

    private func endSelection() {
        choosing = false
        checked.removeAll()
    }

    private var reviewBar: some View {
        HStack(spacing: 10) {
            if choosing {
                Button("取消", action: endSelection).keyboardShortcut(.cancelAction)
                Text("已选 \(checked.count) 项").monospacedDigit()
                Spacer()
                Button("保留所选") { confirming = true }
                    .buttonStyle(.borderedProminent).disabled(checked.isEmpty)
                    .help("取消所选项目的待删除标记")
            } else {
                Label("原件仍在图库", systemImage: "checkmark.shield").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button("选择") { selectionToken = model.media.generation; choosing = true }.disabled(assets.count == 0)
                    .help("选择要保留的照片或视频，一次取消多项标记")
                PhotosGuideButton()
            }
        }.font(.subheadline).lineLimit(1).padding(12).background(accent.opacity(0.07))
    }
}

private struct GridJump: Equatable {
    let index: Int
    let id = UUID()
}

@MainActor private struct ContinuousGrid: View {
    let model: LibraryModel
    let assets: PHFetchResult<PHAsset>
    let source: String
    let rows: GridRows
    let edge: CGFloat
    let choosing: Bool
    @Binding var checked: Set<PreviewKey>
    let jump: GridJump?
    @Binding var firstVisible: Int
    @State private var row: Int?

    init(model: LibraryModel, assets: PHFetchResult<PHAsset>, source: String, rows: GridRows,
         edge: CGFloat, choosing: Bool, checked: Binding<Set<PreviewKey>>,
         jump: GridJump?, firstVisible: Binding<Int>) {
        self.model = model
        self.assets = assets
        self.source = source
        self.rows = rows
        self.edge = edge
        self.choosing = choosing
        self._checked = checked
        self.jump = jump
        self._firstVisible = firstVisible
        self._row = State(initialValue: rows.row(containing: model.position - 1))
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                ForEach(0..<rows.rowCount, id: \.self) { index in
                    ThumbnailRow(model: model, assets: assets, source: source,
                                 indices: rows.indices(in: index), edge: edge,
                                 choosing: choosing, checked: $checked)
                        .frame(height: edge)
                }
            }.scrollTargetLayout().padding(.horizontal, 6).padding(.bottom, 6)
        }
        .accessibilityIdentifier("thumbnail-scroll")
        .scrollPosition(id: $row, anchor: .top)
        .onChange(of: jump) { _, target in
            if let target { row = rows.row(containing: target.index) }
        }
        .onChange(of: row, initial: true) { _, value in
            if let value { firstVisible = value * rows.columns + 1 }
        }
        .onChange(of: rows.columns) { old, _ in
            row = rows.row(containing: (row ?? 0) * old)
        }
        .onChange(of: assets.count) { _, _ in
            row = min(row ?? 0, max(0, rows.rowCount - 1))
        }
    }
}

@MainActor private struct GridLocator: View {
    let total: Int
    let current: Int
    let visible: Int
    let jump: (Int) -> Void
    @State private var showing = false
    @State private var text = ""

    var body: some View {
        Button("定位") { text = ""; showing = true }
            .help("跳到指定序号、当前项目、开头或末尾，不改变筛选进度")
            .popover(isPresented: $showing) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("当前显示第 \(visible.formatted()) 项附近").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        TextField("序号 1–\(total)", text: $text)
                            .textFieldStyle(.roundedBorder).onSubmit(submit)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                        Button("前往", action: submit).disabled(target == nil)
                    }
                    HStack {
                        Button("开头") { go(1) }
                        Spacer()
                        Button("浏览位置") { go(current) }
                        Spacer()
                        Button("末尾") { go(total) }
                    }
                }.padding().frame(width: 250).presentationCompactAdaptation(.popover)
            }
    }

    private var target: Int? {
        guard let value = Int(text), value > 0, value <= total else { return nil }
        return value
    }
    private func submit() { if let target { go(target) } }
    private func go(_ index: Int) { showing = false; jump(index) }
}

// Resolving the PHAsset happens only in a visible row body, never in the
// ForEach that supplies layout IDs to the scroll view.
@MainActor private struct ThumbnailRow: View {
    let model: LibraryModel
    let assets: PHFetchResult<PHAsset>
    let source: String
    let indices: Range<Int>
    let edge: CGFloat
    let choosing: Bool
    @Binding var checked: Set<PreviewKey>

    var body: some View {
        HStack(spacing: 3) {
            ForEach(indices, id: \.self) { index in
                tile(assets.object(at: index), at: index).frame(width: edge, height: edge)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tile(_ asset: PHAsset, at index: Int) -> some View {
        let key = PreviewKey(asset)
        return ThumbnailTile(asset: asset, index: index, selected: model.current?.localIdentifier == key.identifier,
                             marked: model.isMarked(asset), choosing: choosing, checked: checked.contains(key)) { preview in
            if choosing {
                if checked.contains(key) { checked.remove(key) }
                else if preview.key == key && preview.image != nil { checked.insert(key) }
            } else if model.jump(to: asset, in: source) { model.closeGrid(from: preview) }
            else { model.error = "此项目或相簿已变化，请重新选择。" }
        }.id(key)
    }
}

@MainActor private struct ThumbnailTile: View {
    let asset: PHAsset
    let index: Int
    let selected: Bool
    let marked: Bool
    let choosing: Bool
    let checked: Bool
    let select: (ThumbnailPreview) -> Void
    @StateObject private var preview = ThumbnailPreview()

    var body: some View {
        Button { select(preview) } label: { artwork }
            .buttonStyle(.plain).disabled(marked || (choosing && preview.image == nil && !checked))
            .accessibilityIdentifier("tile-\(index)")
            .accessibilityLabel("第 \(index + 1) 项" + (marked ? "，已标记" : ""))
            .accessibilityValue(preview.image != nil ? "预览就绪" : (preview.cloud ? "云端" : "无预览"))
            .help(choosing ? "选择或取消选择第 \(index + 1) 项" : (marked ? "已标记，点待删除相簿复核" : "浏览第 \(index + 1) 项"))
            .accessibilityAddTraits(checked ? .isSelected : [])
            .onAppear { preview.load(asset) }
            .onDisappear { preview.cancel() }
            .onChange(of: asset.modificationDate) { _, _ in preview.cancel(); preview.load(asset) }
    }

    private var artwork: some View {
        Color.secondary.opacity(0.12).aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image = preview.image {
                    #if os(macOS)
                    Image(nsImage: image).resizable().scaledToFill()
                    #else
                    Image(uiImage: image).resizable().scaledToFill()
                    #endif
                } else {
                    VStack {
                        Image(systemName: preview.cloud ? "icloud" : "photo")
                        if let date = asset.creationDate {
                            Text(date.formatted(date: .numeric, time: .omitted)).font(.caption2)
                        }
                    }.foregroundStyle(.secondary)
                }
            }
            .clipped().opacity(marked ? 0.55 : 1)
            .overlay(alignment: .bottomTrailing) {
                if marked || asset.mediaType == .video || asset.isFavorite {
                    Image(systemName: marked ? "tray.fill" : (asset.mediaType == .video ? "play.fill" : "heart.fill"))
                        .font(.caption).foregroundStyle(.white).padding(6)
                        .background(.black.opacity(0.55), in: Circle()).padding(4)
                }
            }
            .overlay {
                if checked || (selected && !choosing) {
                    Rectangle().strokeBorder(.white, lineWidth: 5)
                    Rectangle().strokeBorder(accent, lineWidth: 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                if choosing {
                    Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(checked ? accent : .white)
                        .background(checked ? .white : Color.black.opacity(0.4), in: Circle()).padding(6)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
    }
}
