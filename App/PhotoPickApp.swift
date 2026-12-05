import SwiftUI
import Photos

let accent = Color.indigo

@main @MainActor struct PhotoPickApp: App {
    @State private var model = LibraryModel()
    var body: some Scene {
        #if os(macOS)
        Window("PhotoPick", id: "main") {
            RootView(model: model).frame(minWidth: 840, minHeight: 500)
        }.defaultSize(width: 1120, height: 740)
        Settings { ReviewSettings(model: model) }
        #else
        WindowGroup { RootView(model: model) }
        #endif
    }
}

@MainActor struct RootView: View {
    let model: LibraryModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var expanded: Set<String> = []
    #if os(iOS)
    @State private var showsSettings = false
    #endif
    @State private var column = NavigationSplitViewColumn.detail

    var body: some View {
        Group {
            if !model.authorized || model.pending == nil { setup }
            else {
                NavigationSplitView(preferredCompactColumn: $column) {
                    AlbumSidebar(model: model, column: $column, expanded: $expanded)
                        #if os(iOS)
                        .toolbar { settingsButton }
                        #endif
                } detail: {
                    BrowserView(model: model, media: model.media)
                        #if os(iOS)
                        .toolbar { settingsButton }
                        #endif
                }
            }
        }
        #if os(iOS)
        .sheet(isPresented: $showsSettings) { NavigationStack { ReviewSettings(model: model) } }
        #endif
        .tint(accent)
        .onAppear { model.refreshAccess() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshAccess() }
        }
        .alert(ManagedAlbum.temporary.title, isPresented: Binding(
            get: { model.temporaryPrompt != nil },
            set: { if !$0 { model.temporaryPrompt = nil } }
        ), presenting: model.temporaryPrompt) { prompt in
            Button(prompt.existingID == nil ? "创建临时收藏相簿" : "使用已有相簿") {
                Task {
                    await model.confirmTemporary(prompt)
                    if model.isTemporaryView { column = .detail }
                }
            }
            Button("取消", role: .cancel) { model.temporaryPrompt = nil }
        } message: { prompt in
            Text((prompt.token == nil ? "" : "将当前项目加入临时收藏。") +
                 "这是普通相簿，不改变系统爱心。已在其他设备创建？请等 iCloud 照片同步后再使用已有相簿。")
        }
        .alert("PhotoPick", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("好") { model.error = nil }
        } message: { Text(model.error ?? "") }
    }

    #if os(iOS)
    private var settingsButton: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { model.hold.cancel(); showsSettings = true } label: { Label("设置", systemImage: "gearshape") }
                .accessibilityIdentifier("review-settings").disabled(model.busy)
        }
    }
    #endif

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
                Text(ManagedAlbum.pending.title).font(.title2.bold())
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
}
