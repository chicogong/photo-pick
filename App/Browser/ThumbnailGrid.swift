import SwiftUI
import Photos

@MainActor struct ThumbnailGrid: View {
    @ObservedObject var model: LibraryModel
    let assets: PHFetchResult<PHAsset>
    let source: String
    let close: () -> Void
    @State private var page: Int
    @State private var slider: Double
    @State private var scrubbing = false

    init(model: LibraryModel, assets: PHFetchResult<PHAsset>, source: String, close: @escaping () -> Void) {
        self.model = model
        self.assets = assets
        self.source = source
        self.close = close
        let initial = ThumbnailPages(count: assets.count).page(containing: model.position - 1)
        _page = State(initialValue: initial)
        _slider = State(initialValue: Double(initial))
    }

    private var pages: ThumbnailPages { ThumbnailPages(count: assets.count) }
    private var range: Range<Int> { pages.range(on: page) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("选一张开始筛选").font(.headline)
                Spacer()
                Button("返回浏览", action: close).keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("close-grid")
            }.padding()
            if assets.count > 0 {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 3)], spacing: 3) {
                            ForEach(range, id: \.self) { index in
                                tile(assets.object(at: index), at: index).id(index)
                            }
                        }.padding(.horizontal, 6).padding(.bottom, 6)
                    }
                    .onAppear {
                        if range.contains(model.position - 1) { proxy.scrollTo(model.position - 1, anchor: .center) }
                    }
                }.id(page)
                if pages.lastPage > 0 { pager }
            } else { ContentUnavailableView("相簿为空", systemImage: "photo.stack") }
        }
        .onChange(of: assets.count) { _, _ in setPage(page) }
    }

    private func tile(_ asset: PHAsset, at index: Int) -> some View {
        let marked = model.isMarked(asset)
        return Button {
            if model.jump(to: asset, in: source) { close() }
            else { model.error = "此项目或相簿已变化，请重新选择。" }
        } label: {
            ThumbnailTile(asset: asset, selected: model.current?.localIdentifier == asset.localIdentifier,
                          marked: marked)
                .id(asset.localIdentifier)
        }
        .buttonStyle(.plain).disabled(marked)
        .accessibilityIdentifier("tile-\(index)")
        .accessibilityLabel("第 \(index + 1) 项" + (marked ? "，已标记" : ""))
        .help(marked ? "已标记，可在待删除相簿复核" : "从第 \(index + 1) 项开始")
    }

    private var pager: some View {
        let visible = pages.range(on: Int(slider.rounded()))
        return VStack(spacing: 0) {
            HStack {
                if let date = assets.object(at: visible.lowerBound).creationDate {
                    Text(date.formatted(date: .abbreviated, time: .omitted))
                }
                Spacer()
                Text("\(visible.lowerBound + 1)–\(visible.upperBound) / \(assets.count)").monospacedDigit()
            }.font(.caption).foregroundStyle(.secondary)
            HStack {
                pageButton("上一组", "chevron.left", target: page - 1)
                Slider(value: $slider, in: 0...Double(pages.lastPage), onEditingChanged: { editing in
                    scrubbing = editing
                    if !editing { setPage(Int(slider.rounded())) }
                })
                .accessibilityLabel("快速定位")
                .onChange(of: slider) { _, value in
                    if !scrubbing { page = Int(value.rounded()) }
                }
                pageButton("下一组", "chevron.right", target: page + 1)
            }
        }.padding(.horizontal, 16).padding(.top, 6)
    }

    private func pageButton(_ title: String, _ icon: String, target: Int) -> some View {
        Button { setPage(target) } label: {
            Image(systemName: icon).frame(width: 40, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).disabled(!(0...pages.lastPage).contains(target))
    }

    private func setPage(_ target: Int) {
        page = max(0, min(target, pages.lastPage))
        slider = Double(page)
    }
}

@MainActor private struct ThumbnailTile: View {
    let asset: PHAsset
    let selected: Bool
    let marked: Bool
    @State private var image: PlatformImage?
    @State private var cloud = false
    @State private var request: PHImageRequestID?
    @State private var ticket: UUID?

    var body: some View {
        Color.secondary.opacity(0.12).aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    #if os(macOS)
                    Image(nsImage: image).resizable().scaledToFill()
                    #else
                    Image(uiImage: image).resizable().scaledToFill()
                    #endif
                } else {
                    VStack {
                        Image(systemName: cloud ? "icloud" : "photo")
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
                if selected {
                    Rectangle().strokeBorder(.white, lineWidth: 5)
                    Rectangle().strokeBorder(accent, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
            .onAppear(perform: load)
            .onDisappear(perform: cancel)
            .onChange(of: asset.modificationDate) { _, _ in cancel(); load() }
    }

    private func load() {
        guard ticket == nil else { return }
        let token = UUID()
        ticket = token
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast
        options.deliveryMode = .fastFormat
        request = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 256, height: 256),
            contentMode: .aspectFill, options: options) { result, info in
            let remote = info?[PHImageResultIsInCloudKey] as? Bool == true
            Task { @MainActor in
                guard token == ticket else { return }
                image = result
                cloud = remote
            }
        }
    }

    private func cancel() {
        ticket = nil
        if let request { PHImageManager.default().cancelImageRequest(request) }
        request = nil
        image = nil
        cloud = false
    }
}
