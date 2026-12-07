import SwiftUI

struct ReviewGlassGroup: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @ViewBuilder func body(content: Content) -> some View {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26, *), !opaque {
            GlassEffectContainer(spacing: 6) { content }
        } else { content }
        #else
        content
        #endif
    }
}

extension View {
    func reviewActionStyle(prominent: Bool = false) -> some View {
        modifier(ReviewActionStyle(prominent: prominent))
    }
}

private struct ReviewActionStyle: ViewModifier {
    let prominent: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque

    @ViewBuilder func body(content: Content) -> some View {
        #if os(iOS) && compiler(>=6.2)
        if #available(iOS 26, *), !opaque {
            if prominent { content.buttonStyle(.glassProminent) }
            else { content.buttonStyle(.glass) }
        } else { fallback(content) }
        #else
        fallback(content)
        #endif
    }

    @ViewBuilder private func fallback(_ content: Content) -> some View {
        if prominent { content.buttonStyle(.borderedProminent) }
        else { content.buttonStyle(.bordered) }
    }
}
