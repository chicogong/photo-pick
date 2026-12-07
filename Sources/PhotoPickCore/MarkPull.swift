import Foundation

/// The arm state survives slowing down at release. Pulling back near the
/// starting position or turning sideways gives the user a way to cancel.
struct MarkPull {
    static let range: ClosedRange<Double> = 8...72
    static let defaultDistance: Double = 16
    let distance: CGFloat
    private(set) var armed = false

    init(distance: Double = Self.defaultDistance) {
        let value = distance.isFinite ? distance : Self.defaultDistance
        self.distance = CGFloat(min(Self.range.upperBound, max(Self.range.lowerBound, value)))
    }

    static func isVertical(_ height: CGFloat, across width: CGFloat) -> Bool {
        abs(height) > abs(width) * 1.12
    }

    mutating func update(up: CGFloat, across: CGFloat, upwardSpeed: CGFloat) {
        guard up >= distance * 0.52, Self.isVertical(up, across: across) else {
            armed = false
            return
        }
        if up >= distance || (up >= max(8, (distance * 0.7).rounded()) && upwardSpeed >= 520) { armed = true }
    }
}
