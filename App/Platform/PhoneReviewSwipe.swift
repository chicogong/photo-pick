#if os(iOS)
import SwiftUI

/// Reuse the three existing previews. Only the current page owns a video player.
@MainActor struct PhoneReviewSwipe: ViewModifier {
    let model: LibraryModel
    let token: UUID
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @GestureState private var touching = false
    @State private var origin: UUID?
    @State private var horizontal: Bool?
    @State private var markAllowedAtStart = false
    @State private var offset: CGSize = .zero
    @State private var waiting: UUID?
    @State private var outgoing: UIImage?
    @State private var side = 0
    @State private var slide: UUID?

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Color(white: 0.055)
                if offset.height < 0 && (waiting != nil || origin != nil) {
                    adjacent(model.media.next)
                }
                content
                    .background(Color(white: 0.055))
                    .scaleEffect(reduced || offset.height <= 0 ? 1 : max(0.80, 1 - offset.height / max(1, size.height) * 0.6))
                    .offset(x: reduced ? 0 : offset.width,
                            y: reduced ? 0 : (outgoing != nil && waiting != nil && token != waiting ? 0 : offset.height))
                if side != 0 && !reduced {
                    adjacent(side > 0 ? model.media.next : model.media.previous)
                        .offset(x: offset.width + CGFloat(side) * size.width)
                }
                if let outgoing, let waiting, token != waiting, !reduced {
                    Image(uiImage: outgoing).resizable().scaledToFit()
                        .frame(width: size.width, height: size.height).background(Color(white: 0.055))
                        .offset(y: offset.height).allowsHitTesting(false).accessibilityHidden(true)
                }
                if origin != nil && abs(offset.height) > 26 {
                    let title = offset.height > 0 ? "缩略图" : (model.isProtected ? "收藏保护" : (model.isPendingView ? "复核中" : "待删除"))
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.black.opacity(0.72), in: Capsule()).allowsHitTesting(false)
                }
            }
            .clipped().contentShape(Rectangle())
            .simultaneousGesture(drag(size))
            .onChange(of: token) { _, _ in
                if slide == nil && waiting == nil { reset() }
            }
            .onChange(of: model.undoArrival) { _, arrival in
                guard arrival == model.media.generation, !reduced else { return }
                reset()
                offset = CGSize(width: 0, height: 30)
                withAnimation(.easeOut(duration: 0.14)) { offset = .zero }
            }
        }
        .onChange(of: touching) { _, down in
            if !down { Task { @MainActor in
                await Task.yield()
                if !touching && origin != nil { reset() }
            } }
        }
        .onChange(of: enabled) { _, value in if !value { reset() } }
        .onChange(of: model.media.visible) { _, visible in if !visible { reset() } }
        .onDisappear { reset() }
    }

    @ViewBuilder private func adjacent(_ preview: ThumbnailPreview?) -> some View {
        if let preview {
            PhoneAdjacent(preview: preview).allowsHitTesting(false).accessibilityHidden(true)
        } else { Color(white: 0.055).allowsHitTesting(false) }
    }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { value in
                guard enabled, model.canOperate else { return }
                let interrupted = slide != nil
                if interrupted { reset() }
                guard waiting == nil else { return }
                let d = value.translation
                if origin == nil {
                    guard max(abs(d.width), abs(d.height)) >= 8 else { return }
                    if abs(d.width) > abs(d.height) && d.width > 0 && value.startLocation.x <= 24 { return }
                    origin = token
                    markAllowedAtStart = !interrupted && model.canChangeMembership
                    horizontal = abs(d.width) > abs(d.height)
                    model.hold.cancel()
                }
                guard origin == token else { reset(); return }
                if horizontal == true {
                    side = d.width < 0 ? 1 : -1
                    let edge = d.width > 0 && model.position <= 1 || d.width < 0 && model.finished
                    offset = CGSize(width: max(-size.width, min(size.width, d.width)) * (edge ? 0.18 : 1), height: 0)
                } else {
                    let blocked = d.height < 0 && (!model.canChangeMembership || model.isPendingView)
                    offset = CGSize(width: 0, height: d.height * (d.height > 0 ? 0.38 : (blocked ? 0.2 : 1)))
                }
            }
            .onEnded { value in
                let axis = horizontal
                defer { origin = nil; horizontal = nil }
                guard enabled, origin == token, token == model.media.generation, model.canOperate,
                      let action = ReviewAction.swipe(x: value.translation.width, y: value.translation.height),
                      (axis == true) == (action == .keep || action == .previous) else { rebound(); return }
                switch action {
                case .grid:
                    reset()
                    model.openGrid()
                case .mark:
                    guard markAllowedAtStart, !model.isPendingView, model.canChangeMembership else { rebound(); return }
                    outgoing = model.media.image
                    waiting = token
                    let accepted = model.mark(token: token) { advanced in
                        guard waiting == token else { return }
                        if advanced { finishMark(size.height) } else { reset() }
                    }
                    if !accepted { reset() }
                case .keep, .previous:
                    let old = token
                    let x = offset.width
                    model.perform(action, token: old)
                    guard old != model.media.generation else { rebound(); return }
                    side = action == .keep ? -1 : 1
                    offset = CGSize(width: x + (action == .keep ? size.width : -size.width), height: 0)
                    settle(to: .zero)
                default: rebound()
                }
            }
    }

    private func finishMark(_ height: CGFloat) {
        guard slide == nil, waiting != nil else { return }
        guard outgoing != nil else { reset(); return }
        settle(to: CGSize(width: 0, height: -height))
    }

    private func rebound() {
        if reduced { reset() }
        else {
            withAnimation(.easeOut(duration: 0.15), completionCriteria: .logicallyComplete) { offset = .zero }
            completion: { if origin == nil && slide == nil { side = 0 } }
        }
    }

    private func settle(to target: CGSize) {
        if reduced { reset(); return }
        let id = UUID()
        slide = id
        model.phoneTransition = id
        Task { @MainActor in
            // Commit the incoming page at the finger's release position before easing it home.
            try? await Task.sleep(for: .milliseconds(12))
            guard slide == id else { return }
            withAnimation(.easeOut(duration: 0.16), completionCriteria: .logicallyComplete) {
                offset = target
            } completion: {
                if slide == id { reset() }
            }
        }
    }

    private func reset() {
        if let slide, model.phoneTransition == slide { model.phoneTransition = nil }
        slide = nil
        side = 0
        waiting = nil
        outgoing = nil
        origin = nil
        horizontal = nil
        offset = .zero
    }
}

private struct PhoneAdjacent: View {
    @ObservedObject var preview: ThumbnailPreview
    var body: some View {
        ZStack {
            Color(white: 0.055)
            if let image = preview.image { Image(uiImage: image).resizable().scaledToFit() }
            else { Image(systemName: "icloud").foregroundStyle(.white.opacity(0.65)) }
        }
    }
}
#endif
