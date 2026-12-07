import SwiftUI

@MainActor struct ReviewSettings: View {
    let model: LibraryModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var preferences = model.preferences
        Form {
            #if os(iOS)
            MarkDistanceSection(preferences: preferences)
            #endif
            Section {
                Toggle("长按连续标记", isOn: $preferences.repeatEnabled)
                    .accessibilityIdentifier("repeat-enabled")
                if preferences.repeatEnabled {
                    Picker("每张停留", selection: $preferences.pace) {
                        ForEach(MarkPace.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
            } header: { Text("筛选操作") } footer: {
                #if os(macOS)
                Text("按住 D、主图左键或「待删除」开始连续标记。松开停止。Fn 仍为短按。最近 20 步可逐次撤销。")
                #else
                Text("按住底部「待删除」开始连续标记，松开或移出按钮停止。最近 20 步可逐次撤销。")
                #endif
            }
            Section {
                Toggle("收藏保护", isOn: Binding(get: { model.protectFavorites }, set: { model.protectFavorites = $0 }))
            } footer: {
                Text("保护系统爱心和本机已绑定的临时收藏。设置保存在本机。")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
        .disabled(model.busy)
        .onAppear { model.hold.cancel() }
        .onChange(of: preferences.repeatEnabled) { _, _ in model.hold.cancel() }
        #if os(macOS)
        .frame(width: 430, height: 320)
        #else
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        #endif
    }
}
