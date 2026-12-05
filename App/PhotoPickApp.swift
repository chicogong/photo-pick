import SwiftUI
import Photos

private let accent = Color(red: 0.17, green: 0.46, blue: 0.41)

@main @MainActor struct PhotoPickApp: App {
    @StateObject private var model = LibraryModel()
    var body: some Scene {
        #if os(macOS)
        Window("PhotoPick", id: "main") {
            RootView(model: model).frame(minWidth: 840, minHeight: 500)
        }.defaultSize(width: 1120, height: 740)
        #else
        WindowGroup { RootView(model: model) }
        #endif
    }
}

@MainActor struct RootView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var search = ""
    @State private var column = NavigationSplitViewColumn.detail

    var body: some View {
        Group {
            if !model.authorized || model.pending == nil { setup }
            else {
                NavigationSplitView(preferredCompactColumn: $column) {
                    sidebar
                } detail: {
                    BrowserView(model: model, media: model.media)
                }
            }
        }
        .tint(accent)
        .onAppear { model.refreshAccess() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshAccess() }
        }
        .alert("PhotoPick", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("好") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    private var brand: Image {
        #if os(macOS)
        Image(nsImage: NSImage(named: "Brand") ?? NSApp.applicationIconImage)
        #else
        Image("Brand")
        #endif
    }

    private var setup: some View {
        VStack(spacing: 20) {
            brand.resizable().frame(width: 88, height: 88).accessibilityHidden(true)
            if !model.authorized {
                Text("PhotoPick").font(.system(.largeTitle, design: .rounded).bold())
                Text("轻松筛选，留下值得保留的照片。").foregroundStyle(.secondary)
                Button("允许访问照片") { Task { await model.authorize() } }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Text("需要完全访问图库。标记只加入待删除相簿，原件始终保留。")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text(PendingAlbumPolicy.title).font(.title2.bold())
                Text("所有标记都放在这个相簿里，原件始终保留。").foregroundStyle(.secondary)
                if model.candidates.count == 1, let album = model.candidates.first {
                    Button("使用已有相簿") { model.bind(album) }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                } else if model.candidates.isEmpty {
                    Button("创建待删除相簿") { Task { await model.createPending() } }
                        .buttonStyle(.borderedProminent).controlSize(.large)
                    Text("已在另一台设备创建？请等 iCloud 照片同步后刷新。")
                        .foregroundStyle(.secondary)
                } else {
                    Text("发现多个同名相簿。请在「照片」中核对并重命名多余的相簿，再刷新。")
                }
                Button("刷新相簿") { model.refreshAccess() }.buttonStyle(.borderless)
            }
        }
        .disabled(model.busy).multilineTextAlignment(.center)
        .frame(maxWidth: 340).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var sidebar: some View {
        List {
            if search.isEmpty {
                Section("图库") {
                    ForEach(model.nodes.prefix(3)) { node in row(node) }
                    if let album = model.pending {
                        row(AlbumNode(id: album.localIdentifier, title: "待删除", collection: album), pending: true)
                    }
                }
                Section("我的相簿") {
                    OutlineGroup(Array(model.nodes.dropFirst(3)), children: \.children) { node in
                        if node.children != nil { Label(node.title, systemImage: "folder") }
                        else { row(node) }
                    }
                }
            } else {
                ForEach(matches(model.nodes)) { node in row(node) }
            }
        }
        .navigationTitle("相簿")
        .searchable(text: $search, prompt: "搜索相簿")
        .toolbar {
            Button { model.refreshAlbums() } label: { Label("刷新相簿", systemImage: "arrow.clockwise") }
        }
    }

    private func row(_ node: AlbumNode, pending: Bool = false) -> some View {
        let icon = ["all": "photo.stack", "videos": "video", "screenshots": "viewfinder"][node.id]
        return Button {
            if pending { model.openPending() } else { model.select(node) }
            #if os(macOS)
            NSApp.keyWindow?.makeFirstResponder(nil)
            #endif
            column = .detail
        } label: {
            HStack {
                Label(node.title, systemImage: icon ?? (pending ? "tray" : "rectangle.stack"))
                Spacer(minLength: 4)
                if pending { Text(model.pendingCount.formatted()).monospacedDigit().foregroundStyle(.secondary) }
            }.padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(model.busy).accessibilityIdentifier(pending ? "pending" : node.id)
        .listRowBackground(model.selected?.id == node.id ? accent.opacity(0.15) : Color.clear)
    }

    private func matches(_ nodes: [AlbumNode], path: String = "") -> [AlbumNode] {
        nodes.flatMap { node -> [AlbumNode] in
            let title = path + node.title
            if let children = node.children { return matches(children, path: title + " / ") }
            guard title.localizedCaseInsensitiveContains(search) else { return [] }
            return [AlbumNode(id: node.id, title: title, collection: node.collection)]
        }
    }
}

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
            if model.selected != nil {
                header
                stage(token)
                controls(token).id(token)
            } else { ContentUnavailableView("选择相簿开始", systemImage: "photo.stack") }
        }
        .navigationTitle(model.selected?.title ?? "PhotoPick")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #else
        .background(ReviewKeyboard(model: model, token: token, ready: model.canChangeMembership).frame(width: 0, height: 0))
        #endif
        .onChange(of: token) { _, _ in zoom = 1; initialZoom = 1 }
        .onAppear { shown = true; media.setVisible(phase == .active) }
        .onDisappear { shown = false; media.setVisible(false) }
        .onChange(of: phase) { _, phase in media.setVisible(shown && phase == .active) }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("\(model.position) / \(model.total)").monospacedDigit().fontWeight(.semibold).accessibilityIdentifier("position")
            if let date = model.current?.creationDate {
                Text(date.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
            }
            if model.current?.isFavorite == true {
                Image(systemName: "heart.fill").foregroundStyle(.pink).accessibilityLabel("收藏")
            }
            Spacer(minLength: 0)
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
                    Movie(player: player) { media.displayedVideo(token) }
                        .background(Color(white: 0.055)).opacity(media.ready ? 1 : 0.01)
                        .allowsHitTesting(false)
                }
                if media.failed {
                    VStack(spacing: 8) {
                        Text("暂时无法加载，标记已暂停")
                        Button("重试") { if let asset = model.current { media.load(asset) } }
                    }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                } else if !media.ready { ProgressView().tint(.white).environment(\.colorScheme, .dark) }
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
        #endif
        // Changing the media identity cancels any gesture that started on a different asset.
        .id(token)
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
