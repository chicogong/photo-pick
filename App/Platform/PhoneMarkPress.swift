#if os(iOS)
import SwiftUI

/// The same button owns the finger until release, including while a write is in flight.
@MainActor struct PhoneMarkPress: UIViewRepresentable {
    let model: LibraryModel
    let token: UUID
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func makeUIView(context: Context) -> Surface {
        let button = Surface(type: .system)
        button.addTarget(button, action: #selector(Surface.pressed), for: .touchDown)
        button.addTarget(button, action: #selector(Surface.released), for: .touchUpInside)
        button.addTarget(button, action: #selector(Surface.cancelled), for: [.touchDragExit, .touchCancel, .touchUpOutside])
        button.accessibilityIdentifier = "mark"
        button.accessibilityLabel = "待删除"
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateUIView(_ button: Surface, context: Context) {
        button.model = model
        button.token = token
        let ready = model.canChangeMembership
        var style = UIButton.Configuration.gray()
        #if compiler(>=6.2)
        if #available(iOS 26, *), !opaque { style = .glass() }
        #endif
        style.title = "待删除"
        style.subtitle = model.isProtected ? "收藏保护" : "按住连续标记"
        style.image = UIImage(systemName: "tray.and.arrow.down")
        style.imagePadding = 3
        style.titleAlignment = .center
        style.buttonSize = .small
        style.baseForegroundColor = ready ? .tintColor : .tertiaryLabel
        style.cornerStyle = .capsule
        button.configuration = style
        button.accessibilityTraits = ready ? .button : [.button, .notEnabled]
        // Disabling the control itself would cancel its active touch on every write.
    }

    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.cancelled() }

    final class Surface: UIButton {
        weak var model: LibraryModel?
        var token: UUID?
        @objc func pressed() {
            guard let model, let token else { return }
            model.hold.begin(.button, token: token, on: model)
        }
        @objc func released() {
            if let model { model.hold.release(.button, on: model) }
        }
        @objc func cancelled() { model?.hold.cancel(.button) }

        override func accessibilityActivate() -> Bool {
            guard let model, let token, model.canChangeMembership else { return false }
            model.perform(.mark, token: token)
            return true
        }
    }
}
#endif
