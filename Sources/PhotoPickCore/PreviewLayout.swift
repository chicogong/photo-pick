import Foundation

/// Reserve stable hit regions for each column across portrait/landscape changes.
struct PreviewLayout {
    let side: CGFloat
    let strip: CGFloat
    let previewWidth: CGFloat
    let previewHeight: CGFloat

    init(size: CGSize, previews: Bool) {
        let compact = size.width < 560 && size.height > size.width
        side = previews && !compact ? min(340, size.width * 0.20) : 0
        strip = compact && previews ? min(92, size.height * 0.17) : 0
        previewWidth = compact ? min(150, size.width * 0.4) : side
        previewHeight = compact ? strip : min(480, size.height * 0.75)
    }
}
