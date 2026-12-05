import SwiftUI
import AVKit
import Photos
#if os(macOS)
import AppKit
#endif

@main @MainActor struct SwipeCleanApp: App {
    @StateObject private var model = LibraryModel()
    var body: some Scene {
        #if os(macOS)
        Window("SwipeClean", id: "main") { RootView(model: model) }.defaultSize(width: 1050, height: 720)
        #else
        WindowGroup { RootView(model: model) }
        #endif
    }
}

@MainActor struct RootView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var search = ""
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var started = false
    #if os(macOS)
    @State private var keyboard = KeyboardHandler()
    #endif
    var body: some View {
        Group {
            if !model.authorized { VStack(spacing: 16) { Text("SwipeClean").font(.largeTitle); Text("需要 Apple 照片完整访问权限"); Button("授权 / 重试") { Task { await model.start() } } }.padding() }
            else if model.pending == nil { setup }
            else {
                NavigationSplitView(columnVisibility: $columnVisibility) {
                    List {
                        Section("图库 / 相簿") {
                            OutlineGroup(filtered(model.nodes), children: \.children) { node in
                                if node.children != nil { Label(node.title, systemImage: "folder") }
                                else { Button { model.select(node); showDetail() } label: { Label(node.title, systemImage: "photo.on.rectangle") }.buttonStyle(.plain).disabled(model.busy) }
                            }
                        }
                        Section { Button { model.openPending(); showDetail() } label: { Label("待删除 (\(model.pendingCount))", systemImage: "tray") }.disabled(model.busy) }
                    }.searchable(text: $search, prompt: "搜索相簿")
                        .navigationTitle("相簿")
                        .toolbar { Button { model.reloadAlbums() } label: { Image(systemName: "arrow.clockwise") } }
                } detail: { BrowserView(model: model) }
            }
        }
        .task { if !started { started = true; await model.start() } }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.resume() } else { model.suspend() } }
        .alert("提示", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("好") { model.error = nil } } message: { Text(model.error ?? "") }
        #if os(macOS)
        .onAppear { keyboard.install(model: model) }
        .onDisappear { keyboard.remove() }
        #endif
    }
    private func showDetail() {
        #if os(iOS)
        columnVisibility = .detailOnly
        #endif
    }
    private func filtered(_ nodes: [AlbumNode]) -> [AlbumNode] {
        guard !search.isEmpty else { return nodes }
        return nodes.compactMap { node in
            if node.title.localizedCaseInsensitiveContains(search) { return node }
            if let children = node.children { let matches = filtered(children); if !matches.isEmpty { return AlbumNode(id: node.id, title: node.title, collection: nil, children: matches) } }
            return nil
        }
    }
    private var setup: some View {
        VStack(spacing: 18) {
            Text("选择待删除相簿").font(.title)
            Text("只添加相簿引用，不会删除或移动原件。两台设备请选择同一个已同步的相簿。")
            ForEach(model.candidates, id: \.localIdentifier) { album in
                Button("使用 \(album.localizedTitle ?? "相簿")（\(album.localIdentifier.suffix(8))）") { model.bind(album) }
            }
            Button("创建 SwipeClean · 待删除") { Task { await model.createPending() } }.disabled(model.busy)
            Button("重新读取相簿") { Task { await model.start() } }.disabled(model.busy)
        }.padding().frame(maxWidth: 500)
    }
}

@MainActor struct BrowserView: View {
    @ObservedObject var model: LibraryModel
    @State private var zoom: CGFloat = 1
    @State private var initialZoom: CGFloat = 1
    var body: some View {
        VStack(spacing: 10) {
            if let node = model.selected {
                HStack { Text(node.title).font(.headline); Spacer(); Text("\(model.position) / \(model.total)").monospacedDigit(); Text("待删除 \(model.pendingCount)").foregroundStyle(.secondary) }.padding(.horizontal)
                if model.finished { ContentUnavailableView("本相簿浏览完成", systemImage: "checkmark.circle"); Button("从头浏览") { model.restart() } }
                else if let a = model.current {
                    ZStack {
                        Color.black
                        if a.mediaType == .video && model.videoReady { VideoPlayer(player: model.player) }
                        else if let image = model.image {
                            #if os(macOS)
                            Image(nsImage: image).resizable().scaledToFit().scaleEffect(zoom)
                            #else
                            Image(uiImage: image).resizable().scaledToFit().scaleEffect(zoom)
                            #endif
                        }
                        if model.loading { ProgressView().tint(.white).padding(12).background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8)) }
                    }.clipped().contentShape(Rectangle())
                    .gesture(MagnifyGesture().onChanged { value in if a.mediaType == .image { zoom = min(5, max(1, initialZoom * value.magnification)) } }.onEnded { _ in initialZoom = zoom })
                    #if os(iOS)
                    .simultaneousGesture(DragGesture(minimumDistance: 35).onEnded { v in
                        guard zoom == 1, !model.busy else { return }
                        let x = v.translation.width, y = v.translation.height
                        if abs(y) > abs(x) * 1.3 && y < -85 { model.requestMark() }
                        else if abs(y) > abs(x) * 1.3 && y > 85 { Task { await model.undo() } }
                        else if abs(x) > abs(y) * 1.3 && x < -65 { model.next() }
                        else if abs(x) > abs(y) * 1.3 && x > 65 { model.previous() }
                    })
                    #endif
                    .onChange(of: a.localIdentifier) { _, _ in zoom = 1; initialZoom = 1 }
                    Text(a.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "未知日期").font(.caption).foregroundStyle(.secondary)
                    if a.isFavorite && model.protectFavorites { Text("收藏保护开启").font(.caption) }
                    HStack {
                        Button { Task { await model.undo() } } label: { Label("撤销", systemImage: "arrow.uturn.backward") }.disabled(!model.hasUndo || model.busy)
                        Spacer()
                        if model.isPendingView { Button("移出待删除相簿") { Task { await model.unmarkCurrent() } }.disabled(model.busy) }
                        else {
                            Button { model.requestMark() } label: { Label(markLabel, systemImage: "tray.and.arrow.down") }.disabled(!model.canMark)
                        }
                        Button(keepLabel) { model.next() }.disabled(model.busy)
                        Button { model.previous() } label: { Image(systemName: "chevron.left") }.disabled(model.busy)
                        Spacer()
                        if a.mediaType == .video { Button { model.toggleMute() } label: { Image(systemName: model.muted ? "speaker.slash" : "speaker.wave.2") } }
                        Button { model.toggleProtection() } label: { Image(systemName: model.protectFavorites ? "lock.shield" : "lock.open") }.help("切换收藏保护")
                    }.padding(.horizontal).padding(.bottom, 8)
                }
            } else { ContentUnavailableView("选择相簿开始", systemImage: "photo.on.rectangle") }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var markLabel: String {
        #if os(macOS)
        return "Fn / D · 待删除"
        #else
        return "待删除"
        #endif
    }
    private var keepLabel: String {
        #if os(macOS)
        return "Space · 保留"
        #else
        return "保留"
        #endif
    }
}
