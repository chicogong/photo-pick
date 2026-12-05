import SwiftUI

@MainActor struct PhotosGuideButton: View {
    @State private var showing = false

    var body: some View {
        Button("去「照片」删除") { showing = true }
            .buttonStyle(.borderless).fixedSize()
            .help("查看如何在苹果「照片」中删除原件。PhotoPick 只管理标记。")
            .accessibilityIdentifier("photos-guide")
            .popover(isPresented: $showing) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("在苹果「照片」中删除原件").font(.headline)
                    Text("1. 在「照片」中打开相簿").foregroundStyle(.secondary)
                    Text(ManagedAlbum.pending.title).bold().textSelection(.enabled)
                    Text("2. 核对并选中要删除的项目。")
                    #if os(macOS)
                    Text("3. 按 ⌘ Delete 并确认从图库删除。只按 Delete 会移出相簿，原件仍在。")
                    #else
                    Text("3. 点废纸篓，选择从图库删除并确认。只移出相簿会保留原件。")
                    #endif
                    Text("使用 iCloud 照片时，删除会同步到其他设备。如有误删，请尽快查看「最近删除」。")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("知道了") { showing = false }.keyboardShortcut(.cancelAction)
                        #if os(macOS)
                        Spacer()
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") {
                            Button("打开「照片」") {
                                showing = false
                                NSWorkspace.shared.open(url)
                            }.buttonStyle(.borderedProminent)
                        }
                        #endif
                    }
                }
                .lineLimit(nil).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true).frame(width: 266).padding(18)
                .presentationCompactAdaptation(.popover)
            }
    }
}
