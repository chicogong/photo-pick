import SwiftUI
import Photos

@MainActor struct BrowserView: View {
    @ObservedObject var model: LibraryModel
    @ObservedObject var media: MediaController
    @Environment(\.scenePhase) private var phase
    @State private var shown = false
    @State private var zoom: CGFloat = 1
    @State private var initialZoom: CGFloat = 1

    var body: some View {
        let token = media.generation
        VStack(spacing: 0) {
            if model.showsGrid, let assets = model.assets, let source = model.selected {
                ThumbnailGrid(model: model, assets: assets, source: source.id, close: model.closeGrid)
                    .id(source.id)
            } else if model.selected != nil {
                header
                stage(token)
                controls(token).id(token)
            } else { ContentUnavailableView("选择相簿开始", systemImage: "photo.stack") }
        }
        .navigationTitle(model.selected?.title ?? "PhotoPick")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: token) { _, _ in zoom = 1; initialZoom = 1 }
        .onAppear { shown = true; syncVisibility() }
        .onDisappear { shown = false; media.setVisible(false) }
        .onChange(of: phase) { _, _ in syncVisibility() }
        .onChange(of: model.showsGrid) { _, _ in syncVisibility() }
    }

    private func syncVisibility() {
        media.setVisible(shown && !model.showsGrid && phase == .active)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Button {
                model.openGrid()
            } label: {
                Label("缩略图", systemImage: "square.grid.3x3")
                    .labelStyle(.iconOnly).frame(width: 40, height: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!model.canOperate || model.total == 0)
                .help("从缩略图选择起点").accessibilityIdentifier("grid")
            Text("\(model.position) / \(model.total)").monospacedDigit().fontWeight(.semibold).layoutPriority(1).minimumScaleFactor(0.72).accessibilityIdentifier("position")
            if model.position > 1 && !model.finished {
                Button { model.restart() } label: {
                    Label("从头浏览", systemImage: "backward.end")
                        .labelStyle(.iconOnly).frame(width: 32, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("从头浏览本相簿").disabled(!model.canOperate)
                .accessibilityIdentifier("restart")
            }
            if let date = model.current?.creationDate {
                ViewThatFits(in: .horizontal) {
                    Text(date.formatted(date: .abbreviated, time: .omitted)).fixedSize()
                    Text(date.formatted(.dateTime.month().day())).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }.foregroundStyle(.secondary).layoutPriority(-1)
            }
            if model.current?.isFavorite == true {
                Image(systemName: "heart.fill").foregroundStyle(.pink).accessibilityLabel("收藏")
            }
            Spacer(minLength: 0)
            #if os(macOS)
            HStack(spacing: 0) {
                pageButton(.previous, "chevron.left", "上一张（← / ↑）")
                    .disabled(model.position < 2 && !model.finished)
                pageButton(.next, "chevron.right", "下一张（→ / ↓）")
                    .disabled(model.current == nil)
            }
            .disabled(!model.canOperate)
            #endif
            if model.busy { ProgressView().controlSize(.small) }
            Label(model.pendingCount.formatted(), systemImage: "tray").monospacedDigit()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("待删除 \(model.pendingCount)").accessibilityIdentifier("count")
            Button { model.protectFavorites.toggle() } label: {
                Image(systemName: model.protectFavorites ? "lock.shield" : "lock.open")
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .disabled(model.busy).buttonStyle(.plain)
            .accessibilityLabel(model.protectFavorites ? "关闭收藏保护" : "开启收藏保护")
            .help(model.protectFavorites ? "关闭收藏保护" : "开启收藏保护")
        }
        .font(.subheadline).lineLimit(1).padding(.horizontal, 16)
    }

    private func pageButton(_ action: ReviewAction, _ icon: String, _ title: String) -> some View {
        let token = media.generation
        return Button { model.perform(action, token: token) } label: {
            Image(systemName: icon).frame(width: 36, height: 40).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private func stage(_ token: UUID) -> some View {
        ZStack {
            Color(white: 0.055)
            if model.finished {
                VStack(spacing: 14) {
                    Image(systemName: model.total == 0 ? "photo.stack" : "checkmark.circle")
                        .font(.system(size: 36, weight: .light))
                    Text(model.total == 0 ? "相簿为空" : "已浏览到最后一张").font(.title3.weight(.medium))
                    if model.total > 0 { Button("从头浏览") { model.restart() }.buttonStyle(.bordered) }
                }.foregroundStyle(.white).environment(\.colorScheme, .dark)
            } else {
                if let image = media.image {
                    #if os(macOS)
                    Image(nsImage: image).resizable().scaledToFit().scaleEffect(zoom)
                    #else
                    Image(uiImage: image).resizable().scaledToFit().scaleEffect(zoom)
                    #endif
                }
                if let player = media.player {
                    let attempt = media.video.id
                    Movie(player: player) { media.displayedVideo(attempt) }.id(attempt)
                        .background(Color(white: 0.055)).opacity(media.ready ? 1 : 0.01)
                        .allowsHitTesting(false)
                }
                if !media.ready { loadingStatus(token) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped().contentShape(Rectangle())
        .gesture(MagnifyGesture().onChanged { value in
            if model.current?.mediaType == .image { zoom = min(5, max(1, initialZoom * value.magnification)) }
        }.onEnded { _ in initialZoom = zoom })
        #if os(iOS)
        .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
            guard zoom == 1, value.startLocation.x > 24,
                  let action = ReviewAction.swipe(x: value.translation.width, y: value.translation.height) else { return }
            model.perform(action, token: token)
        })
        #else
        .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { value in
            guard zoom == 1, let action = ReviewAction.horizontalSwipe(
                x: value.translation.width, y: value.translation.height) else { return }
            model.perform(action, token: token)
        })
        #endif
        // Changing the media identity cancels any gesture that started on a different asset.
        .id(token)
        #if os(macOS)
        .background(ReviewKeyboard(model: model, token: token, ready: model.canChangeMembership, swipeEnabled: zoom == 1))
        #endif
        .overlay(alignment: .bottomTrailing) {
            if media.player != nil, !media.failed {
                HStack(spacing: 0) {
                    Button { media.togglePlayback() } label: {
                        Image(systemName: media.paused ? "play.fill" : "pause.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel(media.paused ? "播放" : "暂停")
                    Button { media.toggleMute() } label: {
                        Image(systemName: media.muted ? "speaker.slash" : "speaker.wave.2").frame(width: 44, height: 44)
                    }.accessibilityLabel(media.muted ? "打开声音" : "静音")
                }.buttonStyle(.plain).foregroundStyle(.white).background(.black.opacity(0.55), in: Capsule()).padding(12)
            }
        }
    }

    private func loadingStatus(_ token: UUID) -> some View {
        VStack(spacing: 10) {
            if let failure = media.failure {
                Text(failure)
            } else if let percent = media.percent, percent < 100 {
                Text("正在从 iCloud 下载 · \(percent)%").monospacedDigit()
                ProgressView(value: Double(percent), total: 100).frame(width: 160)
            } else {
                ProgressView()
                if media.slow { Text("视频加载较慢，可继续等待") }
                else if media.video.fallback { Text("正在重新加载视频") }
                else if media.percent == 100 { Text("正在准备播放") }
            }
            if media.failed || media.slow {
                Text("标记已暂停，可继续翻页").font(.caption)
                Button("重试") {
                    if token == media.generation, let asset = model.current { media.load(asset) }
                }.disabled(!model.canOperate).buttonStyle(.bordered)
            }
        }
        .font(.subheadline).multilineTextAlignment(.center)
        .foregroundStyle(.white).tint(.white).environment(\.colorScheme, .dark)
        .padding(14).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
    }

    private func controls(_ token: UUID) -> some View {
        let reviewing = model.isPendingView
        let protected = !reviewing && model.protectFavorites && model.current?.isFavorite == true
        #if os(macOS)
        let hints = ["⌘ Z", "Fn / D", "空格"]
        #else
        let hints = ["下滑", "上滑", "左滑"]
        #endif
        return HStack(spacing: 10) {
            Button { model.perform(.undo, token: token) } label: {
                actionLabel("撤销", hint: hints[0], icon: "arrow.uturn.backward")
            }.disabled(!model.hasUndo).accessibilityIdentifier("undo")
            Button {
                if reviewing { model.removeCurrent(token: token) }
                else { model.perform(.mark, token: token) }
            } label: {
                actionLabel(reviewing ? "移出" : "待删除",
                            hint: reviewing ? "仅移出相簿" : (protected ? "收藏保护" : hints[1]),
                            icon: reviewing ? "tray.and.arrow.up" : "tray.and.arrow.down")
            }.disabled(!model.canChangeMembership).accessibilityIdentifier("mark")
            Button { model.perform(.keep, token: token) } label: {
                actionLabel(reviewing ? "下一张" : "保留", hint: hints[2], icon: reviewing ? "arrow.right" : "checkmark")
            }.buttonStyle(.borderedProminent).disabled(model.current == nil).accessibilityIdentifier("keep")
        }
        .buttonStyle(.bordered).disabled(model.busy)
        .frame(maxWidth: 490).padding(.horizontal, 12).padding(.vertical, 14)
    }

    private func actionLabel(_ title: String, hint: String, icon: String) -> some View {
        VStack(spacing: 3) {
            Label(title, systemImage: icon).labelStyle(.titleAndIcon).font(.subheadline.weight(.semibold))
            Text(hint).font(.caption).opacity(0.8)
        }
        .lineLimit(1).minimumScaleFactor(0.72).frame(maxWidth: .infinity, minHeight: 42)
    }
}
