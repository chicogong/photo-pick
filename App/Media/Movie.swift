import SwiftUI
import AVFoundation

#if os(macOS)
typealias NativeView = NSView
typealias NativeRepresentable = NSViewRepresentable
#else
typealias NativeView = UIView
typealias NativeRepresentable = UIViewRepresentable
#endif

// No transport overlay over the swipe target. Each generation gets its own layer.
struct Movie: NativeRepresentable {
    let player: AVPlayer
    let displayed: @MainActor () -> Void

    final class Surface: NativeView {
        var observation: NSKeyValueObservation?
        #if os(iOS)
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        #endif
    }

    private func surface() -> Surface {
        let view = Surface(frame: .zero)
        #if os(macOS)
        let layer = AVPlayerLayer()
        view.layer = layer
        view.wantsLayer = true
        #else
        let layer = view.layer as! AVPlayerLayer
        #endif
        view.observation = layer.observe(\.isReadyForDisplay, options: [.new]) { layer, _ in
            if layer.isReadyForDisplay { Task { @MainActor in displayed() } }
        }
        layer.player = player
        return view
    }

    #if os(macOS)
    func makeNSView(context: Context) -> Surface { surface() }
    func updateNSView(_ nsView: Surface, context: Context) {}
    #else
    func makeUIView(context: Context) -> Surface { surface() }
    func updateUIView(_ uiView: Surface, context: Context) {}
    #endif
}
