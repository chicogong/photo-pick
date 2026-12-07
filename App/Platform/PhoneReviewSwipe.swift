#if os(iOS)
import Combine
import SwiftUI
import UIKit

/// UIKit tracks the finger and settles each horizontal page. Only the middle
/// page hosts a SwiftUI view or player; neighbors subscribe to existing previews.
@MainActor struct PhoneReviewSwipe: ViewModifier {
    let model: LibraryModel
    let token: UUID
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    func body(content: Content) -> some View {
        PhonePages(content: content, model: model, token: token, enabled: enabled, reduced: reduced)
    }
}

private struct PhonePages<Page: View>: UIViewControllerRepresentable {
    let content: Page
    let model: LibraryModel
    let token: UUID
    let enabled: Bool
    let reduced: Bool

    func makeUIViewController(context: Context) -> Pager<Page> { Pager(content, model: model) }
    func updateUIViewController(_ pager: Pager<Page>, context: Context) {
        pager.update(content, token: token, enabled: enabled, reduced: reduced)
    }
    static func dismantleUIViewController(_ pager: Pager<Page>, coordinator: ()) { pager.cancelInteraction() }
}

private final class PagingScroll: UIScrollView {
    var allowed: () -> Bool = { false }
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === panGestureRecognizer {
            let v = panGestureRecognizer.velocity(in: self)
            // The system back gesture owns a rightward swipe from the leading edge.
            let x = panGestureRecognizer.location(in: self).x - contentOffset.x
            guard allowed(), abs(v.x) > abs(v.y), !(v.x > 0 && x < 24) else { return false }
        }
        return super.gestureRecognizerShouldBegin(gesture)
    }
}

private final class PreviewPage: UIImageView {
    private weak var source: ThumbnailPreview?
    private var subscription: AnyCancellable?

    func show(_ preview: ThumbnailPreview?) {
        guard source !== preview else { return }
        subscription?.cancel()
        source = preview
        image = preview?.image
        subscription = preview?.$image.sink { [weak self] in self?.image = $0 }
    }
}

@MainActor private final class Pager<Page: View>: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let host: UIHostingController<Page>
    private let model: LibraryModel
    private let scroll = PagingScroll()
    private let left = PreviewPage(), right = PreviewPage(), behind = PreviewPage()
    private let leaving = UIImageView(), hint = UILabel()
    private lazy var vertical = UIPanGestureRecognizer(target: self, action: #selector(verticalPan))
    private var token: UUID?, origin: UUID?, lock: UUID?, awaitingMark: UUID?
    private var startCanMark = false
    private var markPull = MarkPull()
    private let thresholdFeedback = UISelectionFeedbackGenerator()
    private var signalled = false
    private var reduced = false
    private var center = 0, pageCount = 1
    private var lastSize = CGSize.zero
    private var undoArrival: UUID?
    private var releaseY: CGFloat = 0

    init(_ content: Page, model: LibraryModel) {
        host = UIHostingController(rootView: content)
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let background = UIColor(white: 0.055, alpha: 1)
        view.backgroundColor = background
        view.clipsToBounds = true
        scroll.delegate = self
        scroll.isPagingEnabled = true
        scroll.decelerationRate = .fast
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        scroll.delaysContentTouches = false
        scroll.panGestureRecognizer.maximumNumberOfTouches = 1
        scroll.allowed = { [weak self] in self?.canBegin == true }
        view.addSubview(scroll)
        for page in [left, right, behind, leaving] {
            page.backgroundColor = background
            page.contentMode = .scaleAspectFit
            page.isAccessibilityElement = false
            page.isUserInteractionEnabled = false
        }
        scroll.addSubview(left)
        scroll.addSubview(right)
        scroll.addSubview(behind)
        addChild(host)
        scroll.addSubview(host.view)
        host.didMove(toParent: self)
        host.view.backgroundColor = background
        view.addSubview(leaving)
        leaving.isHidden = true
        hint.font = .preferredFont(forTextStyle: .subheadline)
        hint.textColor = .white
        hint.backgroundColor = .black.withAlphaComponent(0.7)
        hint.textAlignment = .center
        hint.layer.cornerRadius = 16
        hint.clipsToBounds = true
        hint.isHidden = true
        view.addSubview(hint)
        vertical.maximumNumberOfTouches = 1
        vertical.delegate = self
        view.addGestureRecognizer(vertical)
    }

    private var canBegin: Bool {
        model.canOperate && model.media.visible && awaitingMark == nil
    }

    func update(_ content: Page, token: UUID, enabled: Bool, reduced: Bool) {
        loadViewIfNeeded()
        self.reduced = reduced
        host.rootView = content
        left.show(model.media.previous)
        right.show(model.media.next)
        behind.show(model.media.next)
        let changed = self.token != token
        self.token = token
        let newCenter = model.position > 1 || (model.finished && model.total > 0) ? 1 : 0
        let count = newCenter + 1 + (model.current != nil ? 1 : 0)
        if changed || center != newCenter || pageCount != count {
            if awaitingMark == nil && leaving.isHidden {
                if changed && origin != nil && scroll.isDragging {
                    scroll.panGestureRecognizer.isEnabled = false
                    scroll.panGestureRecognizer.isEnabled = true
                }
                cancelInteraction()
            }
            center = newCenter
            pageCount = count
            layoutPages()
        }
        if scroll.isScrollEnabled != enabled { scroll.isScrollEnabled = enabled; cancelInteraction() }
        vertical.isEnabled = enabled
        if undoArrival != model.undoArrival {
            undoArrival = model.undoArrival
            if undoArrival == token && !reduced {
                host.view.transform = CGAffineTransform(translationX: 0, y: -25)
                UIView.animate(withDuration: 0.14) { self.host.view.transform = .identity }
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if lastSize != view.bounds.size { cancelInteraction(); layoutPages() }
    }

    private func layoutPages() {
        let size = view.bounds.size, w = size.width
        guard w > 0 else { return }
        lastSize = size
        scroll.frame = view.bounds
        scroll.contentSize = CGSize(width: w * CGFloat(pageCount), height: size.height)
        let main = CGRect(origin: CGPoint(x: CGFloat(center) * w, y: 0), size: size)
        left.frame = main.offsetBy(dx: -w, dy: 0)
        right.frame = main.offsetBy(dx: w, dy: 0)
        behind.frame = main
        host.view.bounds = CGRect(origin: .zero, size: size)
        host.view.center = CGPoint(x: main.midX, y: main.midY)
        scroll.setContentOffset(main.origin, animated: false)
        hint.frame = CGRect(x: (w - 116) / 2, y: size.height * 0.64, width: 116, height: 34)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        cancelInteraction()
        begin()
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        let w = scroll.bounds.width
        guard w > 0 else { return }
        let delta = scroll.contentOffset.x - CGFloat(center) * w
        let nativePage = Int((targetContentOffset.pointee.x / w).rounded())
        // Preserve native velocity and deceleration. A short, clean flick can
        // advance even when UIKit's projected resting page is still the center.
        guard nativePage == center, abs(delta) >= 18, delta * velocity.x > 0,
              abs(velocity.x) >= 0.22 || abs(delta) >= w * 0.30 else { return }
        let target = min(pageCount - 1, max(0, center + (delta > 0 ? 1 : -1)))
        targetContentOffset.pointee.x = CGFloat(target) * w
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { finishPage() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finishPage() }
    }

    private func finishPage() {
        guard let origin, token == origin, model.media.generation == origin, scroll.bounds.width > 0 else { return }
        let page = Int((scroll.contentOffset.x / scroll.bounds.width).rounded())
        unlock()
        self.origin = nil
        if page != center { model.perform(page > center ? .keep : .previous, token: origin) }
        if model.media.generation == origin { layoutPages() }
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        let v = vertical.velocity(in: view)
        return canBegin && leaving.isHidden && !scroll.isDragging && !scroll.isDecelerating && abs(v.y) > abs(v.x) * 1.12
    }

    private func begin() {
        model.hold.cancel()
        origin = token
        startCanMark = model.canChangeMembership
        let id = UUID()
        lock = id
        model.phoneTransition = id
    }

    @objc private func verticalPan(_ pan: UIPanGestureRecognizer) {
        let translation = pan.translation(in: view)
        let dy = translation.y
        let speed = pan.velocity(in: view).y
        switch pan.state {
        case .began:
            cancelInteraction()
            begin()
            if startCanMark && !model.isPendingView { thresholdFeedback.prepare() }
            fallthrough
        case .changed:
            guard origin == token else { return }
            behind.isHidden = dy >= 0
            let protected = !startCanMark || model.isPendingView
            let y = dy > 0 ? dy * 0.48 : dy * (protected ? 0.20 : 1)
            host.view.transform = reduced ? .identity : CGAffineTransform(translationX: 0, y: y)
            markPull.update(up: -dy, across: translation.x, upwardSpeed: -speed)
            if markPull.armed && !protected && !signalled {
                thresholdFeedback.selectionChanged()
                signalled = true
            }
            let title: String
            if dy > 0 { title = "缩略图" }
            else if model.isPendingView { title = "复核中" }
            else if model.isProtected { title = "收藏保护" }
            else if !startCanMark { title = "等待预览" }
            else { title = markPull.armed ? "松手标记" : "上滑标记" }
            if hint.text != title { hint.text = title }
            hint.isHidden = abs(dy) < 10
        case .ended:
            markPull.update(up: -dy, across: translation.x, upwardSpeed: -speed)
            let dx = abs(translation.x)
            guard let origin, origin == model.media.generation, abs(dy) > dx * 1.12 else { rebound(); return }
            unlock()
            if dy >= 52 || (dy >= 23 && speed > 460) {
                cancelInteraction()
                model.openGrid()
            } else if startCanMark, !model.isPendingView, model.canChangeMembership,
                      markPull.armed {
                releaseY = host.view.transform.ty
                leaving.image = model.media.image
                awaitingMark = origin
                if !model.mark(token: origin, completion: { [weak self] ok in self?.verified(ok, origin: origin) }) { rebound() }
            } else { rebound() }
        default: rebound()
        }
    }

    private func verified(_ ok: Bool, origin: UUID) {
        guard awaitingMark == origin else { return }
        awaitingMark = nil
        if !ok { rebound(); return }
        hint.isHidden = true
        host.view.transform = .identity
        guard !reduced, leaving.image != nil else { cancelInteraction(); return }
        let id = UUID()
        lock = id
        model.phoneTransition = id
        leaving.frame = view.bounds
        leaving.transform = CGAffineTransform(translationX: 0, y: releaseY)
        leaving.isHidden = false
        UIView.animate(withDuration: 0.15, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.leaving.transform = CGAffineTransform(translationX: 0, y: -self.view.bounds.height)
        } completion: { _ in if self.lock == id { self.cancelInteraction() } }
    }

    private func rebound() {
        origin = nil
        awaitingMark = nil
        unlock()
        hint.isHidden = true
        leaving.image = nil
        UIView.animate(withDuration: reduced ? 0 : 0.14, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.host.view.transform = .identity
        }
    }

    private func unlock() {
        if let lock, model.phoneTransition == lock { model.phoneTransition = nil }
        lock = nil
    }

    func cancelInteraction() {
        markPull = MarkPull()
        signalled = false
        unlock()
        origin = nil
        awaitingMark = nil
        hint.isHidden = true
        behind.isHidden = false
        leaving.layer.removeAllAnimations()
        leaving.isHidden = true
        leaving.transform = .identity
        leaving.image = nil
        host.view.layer.removeAllAnimations()
        host.view.transform = .identity
    }
}
#endif
