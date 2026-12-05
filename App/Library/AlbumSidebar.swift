import SwiftUI
import Photos

@MainActor struct AlbumSidebar: View {
    let model: LibraryModel
    @Binding var column: NavigationSplitViewColumn
    @Binding var expanded: Set<String>
    @State private var search = ""

    private struct Row: Identifiable {
        let node: AlbumNode
        let title: String
        var depth = 0
        var id: String { node.id }
    }

    private var library: [AlbumNode] {
        var nodes: [AlbumNode] = [.all]
        if let album = model.pending {
            nodes.append(AlbumNode(id: album.localIdentifier, title: "待删除", icon: "tray", collection: album))
        }
        nodes.append(AlbumNode(id: model.temporary?.localIdentifier ?? "temporary",
                               title: "临时收藏", icon: "bookmark", collection: model.temporary))
        return nodes
    }

    var body: some View {
        List {
            if search.isEmpty {
                Section("图库") {
                    ForEach(library) { node in row(Row(node: node, title: node.title)) }
                }
                Section("系统分类") {
                    ForEach(model.catalog.types) { node in row(Row(node: node, title: node.title)) }
                }
                Section("我的相簿") {
                    ForEach(rows(model.catalog.folders)) { row($0) }
                }
            } else {
                ForEach(rows(library + model.catalog.types + model.catalog.folders)) { row($0) }
            }
        }
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 215, ideal: 260, max: 420)
        #endif
        .navigationTitle("相簿")
        .searchable(text: $search, prompt: "搜索相簿")
        .toolbar {
            #if os(macOS)
            SettingsLink { Label("设置", systemImage: "gearshape") }.help("打开筛选设置（⌘,）")
            #endif
            Button { model.refreshAlbums() } label: { Label("刷新相簿", systemImage: "arrow.clockwise") }.help("重新读取系统分类、文件夹和相簿")
        }
        .onChange(of: model.selected?.id, initial: true) { _, id in
            if let id, let path = ancestors(of: id, in: model.catalog.folders) { expanded.formUnion(path) }
        }
    }

    // Each row is one button, including its leading indentation, chevron and empty space.
    private func row(_ entry: Row) -> some View {
        let folder = entry.node.children != nil
        let open = expanded.contains(entry.id)
        let pending = model.pending?.localIdentifier == entry.id
        let temporary = entry.id == (model.temporary?.localIdentifier ?? "temporary")
        let selected = model.selected?.id == entry.id
        return Button {
            guard folder || model.canOperate else { return }
            if folder {
                if open { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
            } else if pending {
                model.openPending()
                column = .detail
            } else if temporary {
                model.openTemporary()
                if model.isTemporaryView { column = .detail }
            } else {
                model.select(entry.node)
                column = .detail
            }
            #if os(macOS)
            NSApp.keyWindow?.makeFirstResponder(nil)
            #endif
        } label: {
            HStack(spacing: 7) {
                if folder {
                    Image(systemName: open ? "chevron.down" : "chevron.right")
                        .font(.caption.bold()).foregroundStyle(.secondary).frame(width: 12)
                }
                Image(systemName: entry.node.icon).foregroundStyle(accent).frame(width: 20)
                Text(entry.title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if !folder { AlbumProgress(model: model, id: entry.id, pending: pending, temporary: temporary) }
            }
            .padding(.leading, 10 + CGFloat(min(entry.depth, 5) * 17)).padding(.trailing, 10)
            .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(folder ? (open ? "收起文件夹" : "展开文件夹") : (pending ? "复核待删除项目，可单张或批量取消标记" : entry.title))
        .accessibilityIdentifier(pending ? "pending" : (temporary ? "temporary" : entry.id))
        .accessibilityValue(folder ? (open ? "已展开" : "已折叠") : "")
        .listRowInsets(EdgeInsets())
        .listRowBackground(selected ? accent.opacity(0.15) : Color.clear)
    }

    private var rowHeight: CGFloat {
        #if os(macOS)
        return 32
        #else
        return 46
        #endif
    }

    private func rows(_ nodes: [AlbumNode], depth: Int = 0, path: String = "") -> [Row] {
        var result: [Row] = []
        for node in nodes {
            let fullTitle = path + node.title
            if search.isEmpty { result.append(Row(node: node, title: node.title, depth: depth)) }
            if let children = node.children {
                if !search.isEmpty || expanded.contains(node.id) {
                    result += rows(children, depth: depth + 1, path: fullTitle + " / ")
                }
            } else if !search.isEmpty && (fullTitle.localizedCaseInsensitiveContains(search) || (node.id == "screenshots" && search == "截图")) {
                result.append(Row(node: node, title: fullTitle))
            }
        }
        return result
    }

    private func ancestors(of id: String, in nodes: [AlbumNode]) -> [String]? {
        for node in nodes {
            if node.id == id { return [] }
            if let children = node.children, let path = ancestors(of: id, in: children) {
                return [node.id] + path
            }
        }
        return nil
    }
}

@MainActor private struct AlbumProgress: View {
    let model: LibraryModel
    let id: String
    let pending: Bool
    let temporary: Bool

    private var value: String? {
        if pending { return model.pendingCount.formatted() }
        if temporary { return model.temporaryCount.formatted() }
        if model.selected?.id == id {
            if model.finished {
                if model.total == 0 { return "空相簿" }
                return model.endUpdate.start == nil ? "已到末尾" : "有更新"
            }
            return model.position > 1 ? "第 \(model.position.formatted()) 项" : nil
        }
        guard let saved = model.bookmarks[id] else { return nil }
        if saved.completed { return "已到末尾" }
        return saved.index > 0 ? "第 \((saved.index + 1).formatted()) 项" : nil
    }

    var body: some View {
        if let value { Text(value).font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize() }
    }
}
