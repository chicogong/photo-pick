#if os(iOS)
import SwiftUI

/// Keep per-frame drag updates local to the photo canvas.
@MainActor struct PhoneReviewSwipe: ViewModifier {
    let model: LibraryModel
    let token: UUID
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var drag: CGSize?
    @State private var origin: UUID?

    func body(content: Content) -> some View {
        let movement = drag ?? .zero
        let horizontal = abs(movement.width) > 1.3 * abs(movement.height)
        let down = movement.height > 1.3 * abs(movement.width) ? max(0, movement.height) : 0
        let progress = min(1, down / 100)
        content
            .scaleEffect(reduceMotion ? 1 : 1 - 0.06 * progress)
            .offset(x: horizontal && !reduceMotion ? min(70, max(-70, movement.width * 0.5)) : 0,
                    y: reduceMotion ? 0 : 12 * progress)
            .background(Color(white: 0.055))
            .simultaneousGesture(DragGesture(minimumDistance: 12)
                .updating($drag) { value, state, _ in
                    if enabled { state = value.translation }
                }
                .onChanged { _ in
                    if origin == nil { origin = token }
                }
                .onEnded { value in
                    defer { origin = nil }
                    guard enabled, origin == token, token == model.media.generation,
                          let action = ReviewAction.swipe(x: value.translation.width, y: value.translation.height)
                    else { return }
                    if action == .previous && value.startLocation.x <= 24 { return }
                    model.perform(action, token: token)
                })
            .onChange(of: drag == nil) { _, ended in if ended { origin = nil } }
    }
}
#endif
