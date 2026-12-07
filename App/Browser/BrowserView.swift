import SwiftUI
import Photos

@MainActor struct BrowserView: View {
    let model: LibraryModel
    let media: MediaController
    @Environment(\.scenePhase) private var phase
    @State private var shown = false
    @State private var zoom: CGFloat = 1
    @State private var initialZoom: CGFloat = 1
    #if os(iOS)
    @State private var pan: CGSize = .zero
    @State private var panOrigin: CGSize = .zero
    #endif

    var body: some View {
        let token = media.generation
        VStack(spacing: 0) {
            if model.showsGrid, let assets = model.assets, let source = model.selected {
                ThumbnailGrid(model: model, assets: assets, source: source.id, close: { model.closeGrid() })
                    .id(source.id)
            } else if model.selected != nil {
                header
                stage(token)
                if let asset = model.current {
                    #if os(iOS)
                    HStack {
                        AssetInfoBar(asset: asset).id(PreviewKey(asset))
                        Spacer(minLength: 4)
                        if !model.isPendingView { saveButton(token) }
                    }.padding(.horizontal, 16)
                    #else
                    AssetInfoBar(asset: asset).id(PreviewKey(asset))
                    #endif
                }
                Group {
                    if model.isPendingView { pendingControls(token).id(token) }
                    else { controls(token) }
                }.modifier(ReviewGlassGroup())
                #if os(iOS)
                .allowsHitTesting(model.phoneTransition == nil)
                #endif
            } else { ContentUnavailableView("选择相簿开始", systemImage: "photo.stack") }
        }
        .navigationTitle(model.selected?.title ?? "PhotoPick")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            media.releaseNeighbors()
        }
        .onChange(of: zoom) { _, value in
            if value <= 1 { pan = .zero; panOrigin = .zero }
        }
        #endif
        .onChange(of: token) { _, _ in zoom = 1; initialZoom = 1 }
        .onAppear { shown = true; syncVisibility() }
        .onDisappear { shown = false; model.hold.cancel(); media.setVisible(false) }
        .onChange(of: zoom) { _, value in if value != 1 { model.hold.cancel() } }
        .onChange(of: phase) { _, _ in syncVisibility() }
        .onChange(of: model.showsGrid) { _, _ in syncVisibility() }
    }

    private func syncVisibility() {
        let visible = shown && !model.showsGrid && phase == .active
        if !visible { model.hold.cancel() }
        media.setVisible(visible)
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
                #if os(iOS)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: model.perform(.next, token: media.generation)
                    case .decrement: model.perform(.previous, token: media.generation)
                    @unknown default: break
                    }
                }
                #endif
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
                Image(systemName: "heart.fill").foregroundStyle(.pink).accessibilityLabel("系统收藏").help("已在苹果「照片」中点亮爱心")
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
            #if os(macOS)
            if !model.isPendingView { saveButton(media.generation) }
            #endif
            if !model.isPendingView {
                Button { model.openPending() } label: {
                    Label(model.pendingCount.formatted(), systemImage: "tray").monospacedDigit()
                        .frame(minHeight: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!model.canOperate)
                .accessibilityLabel("待删除 \(model.pendingCount)").accessibilityIdentifier("count")
                .help("打开待删除相簿，复核或取消标记")
                Button { model.protectFavorites.toggle() } label: {
                    Label(model.protectFavorites ? "收藏保护" : "保护已关",
                          systemImage: model.protectFavorites ? "lock.shield" : "lock.open")
                        #if os(iOS)
                        .labelStyle(.iconOnly)
                        #endif
                        .foregroundStyle(model.protectFavorites ? accent : Color.orange)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }.disabled(model.busy).buttonStyle(.plain)
                .accessibilityLabel(model.protectFavorites ? "关闭收藏保护" : "开启收藏保护")
                .help(model.protectFavorites
                      ? "收藏保护已开启。系统爱心和已绑定的临时收藏不能标记为待删除。点此关闭。"
                      : "收藏保护已关闭。点此保护系统爱心和已绑定的临时收藏。")
            } else { PhotosGuideButton() }
        }
        .font(.subheadline).lineLimit(1).padding(.horizontal, 16)
    }

    private func saveButton(_ token: UUID) -> some View {
        Button { model.toggleTemporary(token: token) } label: {
            Label(model.isSaved ? "已临时收藏" : "临时收藏", systemImage: model.isSaved ? "bookmark.fill" : "bookmark")
                #if os(macOS)
                .labelStyle(.iconOnly)
                #endif
                .font(.subheadline.weight(.medium))
                .foregroundStyle(model.isSaved ? accent : Color.primary)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .id(token).buttonStyle(.plain).disabled(!model.canReview)
        .accessibilityLabel(model.isSaved ? "移出临时收藏" : "加入临时收藏")
        .accessibilityIdentifier("save").help(model.isSaved ? "移出临时收藏（T）" : "加入临时收藏（T）")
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
                    if model.total > 0 {
                        switch model.endUpdate {
                        case .checking:
                            ProgressView("正在检查相簿更新").controlSize(.small)
                        case .appended(_, let count):
                            Button("浏览末尾新增的 \(count) 项") { model.resumeChanges() }
                                .buttonStyle(.borderedProminent).accessibilityIdentifier("resume-changes")
                        case .changed(let start):
                            Text("之前的位置有新增、移除或编辑").font(.callout)
                            Button("从第 \(start + 1) 项附近复核") { model.resumeChanges() }
                                .buttonStyle(.borderedProminent).accessibilityIdentifier("resume-changes")
                        case .legacy(let after):
                            if after != nil {
                                Button("从上次末尾继续") { model.resumeChanges() }
                                    .buttonStyle(.borderedProminent).accessibilityIdentifier("resume-changes")
                            }
                            Text("旧进度记录了末尾位置。要复核更早插入的项目，可从头浏览。").font(.callout)
                        case .unchanged: EmptyView()
                        }
                        Button("从头浏览") { model.restart() }.buttonStyle(.bordered)
                    }
                }.foregroundStyle(.white).environment(\.colorScheme, .dark)
            } else {
                #if os(iOS)
                GeometryReader { geometry in
                    canvas(token).simultaneousGesture(DragGesture(minimumDistance: 2).onChanged { value in
                        guard zoom > 1, let asset = model.current else { return }
                        let size = geometry.size
                        let fit = min(size.width / CGFloat(max(1, asset.pixelWidth)),
                                      size.height / CGFloat(max(1, asset.pixelHeight)))
                        let dx = max(0, (CGFloat(asset.pixelWidth) * fit * zoom - size.width) / 2)
                        let dy = max(0, (CGFloat(asset.pixelHeight) * fit * zoom - size.height) / 2)
                        pan = CGSize(width: min(dx, max(-dx, panOrigin.width + value.translation.width)),
                                     height: min(dy, max(-dy, panOrigin.height + value.translation.height)))
                    }.onEnded { _ in panOrigin = pan }, including: zoom > 1 ? .all : .none)
                }
                #else
                GeometryReader { geometry in
                    let size = geometry.size
                    let previews = zoom == 1 && model.total > 1
                    let layout = PreviewLayout(size: size, previews: previews)
                    let side = layout.side
                    let strip = layout.strip
                    ZStack {
                        canvas(token)
                            .frame(width: size.width - 2 * side, height: size.height - strip)
                            .offset(y: -strip / 2)
                        if previews {
                            HStack(spacing: 0) {
                                neighbor(media.previous, action: .previous, token: token)
                                    .frame(width: layout.previewWidth)
                                Spacer(minLength: 0)
                                neighbor(media.next, action: .next, token: token)
                                    .frame(width: layout.previewWidth)
                            }
                            .frame(height: layout.previewHeight)
                            .offset(y: strip > 0 ? (size.height - strip) / 2 : 0)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                }
                #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped().contentShape(Rectangle())
        .gesture(MagnifyGesture().onChanged { value in
            if model.current?.mediaType == .image { zoom = min(5, max(1, initialZoom * value.magnification)) }
        }.onEnded { _ in initialZoom = zoom })
        #if os(iOS)
        .modifier(PhoneReviewSwipe(model: model, token: token, enabled: zoom == 1))
        #else
        .modifier(ReviewTrackpad(model: model, token: token, ready: model.canChangeMembership, enabled: zoom == 1))
        #endif
    }

    @ViewBuilder private func neighbor(_ preview: ThumbnailPreview?, action: ReviewAction, token: UUID) -> some View {
        if let preview {
            let name = action == .previous ? "上一张" : "下一张"
            Button { model.perform(action, token: token) } label: {
                SidePreview(preview: preview, previous: action == .previous)
            }
            .buttonStyle(.plain).disabled(!model.canOperate).accessibilityLabel(name)
            .accessibilityIdentifier(action == .previous ? "preview-previous" : "preview-next").help(name)
        } else { Color.clear.allowsHitTesting(false) }
    }

    private func canvas(_ token: UUID) -> some View {
        ZStack {
            if let image = media.image {
                Image(preview: image).resizable().scaledToFit().scaleEffect(zoom)
                    #if os(iOS)
                    .offset(pan)
                    #endif
            }
            if let player = media.player {
                let attempt = media.video.id
                Movie(player: player) { media.displayedVideo(attempt) }.id(attempt)
                    .background(Color(white: 0.055)).opacity(media.ready ? 1 : 0.01)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        #if os(macOS)
        .overlay {
            ReviewMouse(model: model, token: token, canMark: model.canChangeMembership && !model.isPendingView,
                        enabled: zoom == 1 && model.canOperate && media.visible, perform: model.perform)
                .help(model.isPendingView ? "右键下一张" : "左键标记待删除 · 右键下一张")
        }
        #endif
        .overlay {
            if !media.ready && (media.image == nil || model.current?.mediaType == .video) {
                loadingStatus(token)
            }
        }
        .overlay(alignment: .topLeading) {
            if !media.ready, media.image != nil, model.current?.mediaType == .image {
                HStack(spacing: 6) {
                    if let percent = media.percent, !media.failed {
                        Text("iCloud · \(percent)%").monospacedDigit()
                    } else { Text(media.failed ? "仅有预览" : "预览") }
                    if media.failed {
                        Button("重试") {
                            if token == media.generation, let current = model.current { media.load(current) }
                        }.buttonStyle(.plain).disabled(!model.canOperate)
                    }
                }
                .font(.caption).foregroundStyle(.white).padding(8)
                .background(.black.opacity(0.55), in: Capsule()).padding(8)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if media.player != nil, !media.failed {
                HStack(spacing: 0) {
                    Button { media.togglePlayback() } label: {
                        Image(systemName: media.paused ? "play.fill" : "pause.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel(media.paused ? "播放" : "暂停").help(media.paused ? "继续播放（P）" : "暂停播放（P）")
                    Button { media.toggleMute() } label: {
                        Image(systemName: media.muted ? "speaker.slash" : "speaker.wave.2").frame(width: 44, height: 44)
                    }.accessibilityLabel(media.muted ? "打开声音" : "静音").help(media.muted ? "打开声音（M）" : "静音（M）")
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
                else if media.percent == 100 { Text(model.current?.mediaType == .video ? "正在准备播放" : "正在准备照片") }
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
        let protected = model.isProtected
        #if os(macOS)
        let hints = ["⌘ Z", "主图左键 · Fn / D", "空格 · 右键翻页"]
        #else
        let hints = ["上一步", "上滑", "左滑"]
        #endif
        return HStack(spacing: 10) {
            Button { model.perform(.undo, token: token) } label: {
                actionLabel(model.hasUndo ? "撤销 · \(model.undoCount)" : "撤销", hint: hints[0], icon: "arrow.uturn.backward")
            }.id(token).disabled(!model.hasUndo || model.busy).accessibilityIdentifier("undo").help("撤销当前相簿最近一次标记或保留")
            if model.preferences.repeatEnabled {
                #if os(iOS)
                PhoneMarkPress(model: model, token: token)
                    .frame(maxWidth: .infinity).frame(height: 48)
                #else
                markButton(token, hint: protected ? "收藏保护" : "按住连续标记")
                    .overlay {
                        ReviewMouse(model: model, owner: .button, token: token, canMark: model.canChangeMembership,
                                    enabled: model.canOperate && media.visible, perform: model.perform)
                            .accessibilityHidden(true)
                    }
                #endif
            } else {
                markButton(token, hint: protected ? "收藏保护" : hints[1]).id(token)
            }
            Button { model.perform(.keep, token: token) } label: {
                actionLabel("保留", hint: hints[2], icon: "checkmark")
            }.id(token).reviewActionStyle(prominent: true).disabled(model.current == nil || model.busy).accessibilityIdentifier("keep")
                .help("不加标记，继续下一张")
        }
        .reviewActionStyle()
        .frame(maxWidth: 490).padding(.horizontal, 12).padding(.bottom, 10).padding(.top, 2)
    }

    private func markButton(_ token: UUID, hint: String) -> some View {
        Button { model.perform(.mark, token: token) } label: {
            actionLabel("待删除", hint: hint, icon: "tray.and.arrow.down")
        }
        .disabled(!model.canChangeMembership).accessibilityIdentifier("mark")
        .help(model.isProtected ? "系统爱心或临时收藏受保护" : "加入待删除相簿并继续")
    }

    private func pendingControls(_ token: UUID) -> some View {
        HStack(spacing: 10) {
            Button { model.openGrid() } label: {
                actionLabel("待删除列表", hint: "批量复核", icon: "square.grid.3x3")
            }.help("返回待删除列表，选择多项取消标记")
            Button { model.removeCurrent(token: token) } label: {
                actionLabel("保留这张", hint: "取消待删除", icon: "arrow.uturn.backward")
            }
            .reviewActionStyle(prominent: true).disabled(!model.canChangeMembership)
            .accessibilityIdentifier("mark").help("仅从待删除相簿移出当前项目，原件不变（K）")
            Button { model.perform(.next, token: token) } label: {
                actionLabel("下一张", hint: "保留标记", icon: "arrow.right")
            }.disabled(model.current == nil).accessibilityIdentifier("keep").help("保留待删除标记，继续复核")
        }
        .reviewActionStyle().disabled(model.busy)
        .frame(maxWidth: 490).padding(.horizontal, 12).padding(.bottom, 10)
    }

    private func actionLabel(_ title: String, hint: String, icon: String) -> some View {
        VStack(spacing: 3) {
            Label(title, systemImage: icon).labelStyle(.titleAndIcon).font(.subheadline.weight(.semibold))
            Text(hint).font(.caption).opacity(0.8)
        }
        .lineLimit(1).minimumScaleFactor(0.72).frame(maxWidth: .infinity, minHeight: 42)
    }
}

private extension Image {
    init(preview: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: preview)
        #else
        self.init(uiImage: preview)
        #endif
    }
}

@MainActor private struct SidePreview: View {
    @ObservedObject var preview: ThumbnailPreview
    let previous: Bool
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 4) {
            if previous { chevron }
            Group {
                if let image = preview.image {
                    Image(preview: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8)).opacity(hovered ? 1 : 0.84)
                } else {
                    Image(systemName: preview.cloud ? "icloud" : "photo").foregroundStyle(.white.opacity(0.5))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if !previous { chevron }
        }
        .padding(6).clipped().contentShape(Rectangle())
        .onHover { hovered = $0 }.animation(.easeOut(duration: 0.12), value: hovered)
    }

    private var chevron: some View {
        Image(systemName: previous ? "chevron.left" : "chevron.right")
            .font(.caption.bold()).foregroundStyle(.white.opacity(0.65))
    }
}


#if os(macOS)
@MainActor private struct ReviewTrackpad: ViewModifier {
    let model: LibraryModel
    let token: UUID
    let ready: Bool
    let enabled: Bool
    @State private var progress = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(reduceMotion ? 1 : 1 - 0.07 * progress)
            .offset(y: reduceMotion ? 0 : 12 * progress)
            .background(Color(white: 0.055))
            .background(ReviewKeyboard(model: model, token: token, ready: ready, swipeEnabled: enabled) { value, cancelled in
                if cancelled && !reduceMotion {
                    withAnimation(.easeOut(duration: 0.12)) { progress = value }
                } else { progress = value }
            })
            .onChange(of: token) { _, _ in progress = 0 }
    }
}
#endif
