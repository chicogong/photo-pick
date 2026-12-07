#if os(iOS)
import UIKit

/// Track from touch-down. UIPanGestureRecognizer can discard part of a short
/// drag before recognition begins, which makes small user-selected distances unreliable.
@MainActor final class VerticalReviewDrag: UIGestureRecognizer {
    private var first: CGPoint?
    private var last = CGPoint.zero
    private var time: TimeInterval = 0
    private(set) var travel = CGPoint.zero
    private(set) var velocityY: CGFloat = 0

    func updateMark(_ pull: inout MarkPull) {
        pull.update(up: -travel.y, across: travel.x, upwardSpeed: -velocityY)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard first == nil, touches.count == 1, let touch = touches.first, let view else {
            state = state == .possible ? .failed : .cancelled
            return
        }
        last = touch.location(in: view)
        first = last
        time = touch.timestamp
    }

    private func measure(_ touch: UITouch) {
        guard let first, let view else { return }
        let p = touch.location(in: view)
        travel = CGPoint(x: p.x - first.x, y: p.y - first.y)
        let dt = touch.timestamp - time
        if dt > 0 { velocityY = (p.y - last.y) / dt }
        time = touch.timestamp
        last = p
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        measure(touch)
        if state == .possible {
            let x = abs(travel.x), y = abs(travel.y)
            if x >= 6 && x >= y { state = .failed }
            else if y >= 5 && MarkPull.isVertical(y, across: x) { state = .began }
        } else if state == .began || state == .changed { state = .changed }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { measure(touch) }
        state = state == .possible ? .failed : .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = state == .possible ? .failed : .cancelled
    }

    override func reset() {
        super.reset()
        first = nil
        travel = .zero
        velocityY = 0
    }
}
#endif
