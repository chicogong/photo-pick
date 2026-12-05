import SwiftUI
import Photos

let accent = Color(red: 0.015, green: 0.47, blue: 0.50)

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
    @State private var expanded: Set<String> = []
    @State private var column = NavigationSplitViewColumn.detail

    var body: some View {
        Group {
            if !model.authorized || model.pending == nil { setup }
            else {
                NavigationSplitView(preferredCompactColumn: $column) {
                    AlbumSidebar(model: model, column: $column, expanded: $expanded)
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
}
