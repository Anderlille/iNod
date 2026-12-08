import SwiftUI
import UIKit

/// Presents the feed reader outside the system zoom transition, so an edge swipe can reverse
/// the current visual progress even while the reader is still being presented.
struct InterruptibleZoomPresenter<Content: View>: UIViewControllerRepresentable {
    typealias ContentBuilder = (@escaping () -> Void) -> Content

    let presentationID: Int?
    let sourceFrame: CGRect
    let allowsDismissalGestures: Bool
    let onDismiss: () -> Void
    @ViewBuilder let content: ContentBuilder

    func makeCoordinator() -> Coordinator {
        Coordinator(content: content, onDismiss: onDismiss)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view = UIView()
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        let coordinator = context.coordinator
        coordinator.content = content
        coordinator.onDismiss = onDismiss
        coordinator.sourceFrame = sourceFrame
        coordinator.allowsDismissalGestures = allowsDismissalGestures
        coordinator.sync(presentationID: presentationID, from: controller)
    }

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: Coordinator) {
        coordinator.reader?.onDismiss = nil
        coordinator.reader?.dismissImmediately()
    }

    @MainActor final class Coordinator {
        var content: ContentBuilder
        var onDismiss: () -> Void
        var sourceFrame: CGRect = .zero
        var allowsDismissalGestures = true
        weak var reader: InterruptibleZoomViewController?
        private weak var presenter: UIViewController?
        private var requestedID: Int?
        private var presentedID: Int?
        private var scheduledID: Int?

        init(content: @escaping ContentBuilder, onDismiss: @escaping () -> Void) {
            self.content = content
            self.onDismiss = onDismiss
        }

        func sync(presentationID: Int?, from presenter: UIViewController) {
            self.presenter = presenter
            requestedID = presentationID
            guard let presentationID else {
                scheduledID = nil
                if presentedID != nil { reader?.dismissImmediately() }
                return
            }
            if presentedID == presentationID {
                if let reader {
                    reader.allowsDismissalGestures = allowsDismissalGestures
                    reader.updateContent(makeContent(for: reader))
                }
                updateSourceFrame(on: presenter)
                return
            }
            if presentedID != nil {
                reader?.dismissImmediately()
                return
            }
            guard scheduledID != presentationID else { return }
            scheduledID = presentationID
            DispatchQueue.main.async { [weak self, weak presenter] in
                guard let self, let presenter else { return }
                self.scheduledID = nil
                guard self.requestedID == presentationID, self.presentedID == nil,
                      presenter.view.window != nil, presenter.presentedViewController == nil else {
                    if self.requestedID == presentationID { self.onDismiss() }
                    return
                }

                let frame = presenter.view.convert(self.sourceFrame, to: nil)
                let reader = InterruptibleZoomViewController(sourceFrame: frame)
                reader.onDismiss = { [weak self, weak reader] in
                    guard let self, let reader, self.presentedID == presentationID else { return }
                    self.presentedID = nil
                    self.reader = nil
                    if self.requestedID == nil || self.requestedID == presentationID {
                        self.requestedID = nil
                        self.onDismiss()
                    }
                    if let latest = self.requestedID, let presenter = self.presenter {
                        self.sync(presentationID: latest, from: presenter)
                    }
                }
                let hosting = UIHostingController(rootView: self.makeContent(for: reader))
                hosting.view.backgroundColor = .clear
                reader.attach(hosting)
                self.reader = reader
                self.presentedID = presentationID
                presenter.present(reader, animated: false)
            }
        }

        private func makeContent(for reader: InterruptibleZoomViewController) -> AnyView {
            AnyView(content { [weak reader] in reader?.dismissWithZoom() })
        }

        private func updateSourceFrame(on presenter: UIViewController) {
            guard let reader else { return }
            reader.sourceFrame = presenter.view.convert(sourceFrame, to: nil)
        }
    }
}

/// A non-animated modal host whose content owns the entire zoom animation. UIKit therefore never
/// needs to reverse a navigation transition that is still running; all gestures operate on one view.
final class InterruptibleZoomViewController: UIViewController, UIGestureRecognizerDelegate {
    var sourceFrame: CGRect
    var onDismiss: (() -> Void)?
    var allowsDismissalGestures = true

    private var hosting: UIHostingController<AnyView>?
    private let backdrop = UIView()
    private let contentClip = UIView()
    private var edgePan: UIScreenEdgePanGestureRecognizer?
    private var downPan: UIPanGestureRecognizer?

    private var animator: UIViewPropertyAnimator?
    private var currentProgress: CGFloat = 0
    private var interactionStartProgress: CGFloat = 0
    private var sourceTransform = CGAffineTransform.identity
    private var sourceCornerRadius: CGFloat = 0
    private var didAppearOnce = false
    private var didNotifyDismissal = false
    private var isInteracting = false
    private var isSettlingToDismiss = false
    private weak var interactionScrollView: UIScrollView?

    init(sourceFrame: CGRect) {
        self.sourceFrame = sourceFrame
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func attach(_ hosting: UIHostingController<AnyView>) {
        self.hosting = hosting
    }

    func updateContent(_ content: AnyView) {
        hosting?.rootView = content
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.accessibilityViewIsModal = true

        backdrop.backgroundColor = UIColor(Color.seekCanvas)
        backdrop.alpha = 0
        view.addSubview(backdrop)

        contentClip.backgroundColor = UIColor(Color.seekCanvas)
        contentClip.clipsToBounds = true
        contentClip.layer.cornerCurve = .continuous
        view.addSubview(contentClip)

        if let hosting {
            addChild(hosting)
            contentClip.addSubview(hosting.view)
            hosting.didMove(toParent: self)
        }

        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgePan(_:)))
        edge.edges = view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? .right : .left
        edge.delegate = self
        view.addGestureRecognizer(edge)
        edgePan = edge

        let down = UIPanGestureRecognizer(target: self, action: #selector(handleDownPan(_:)))
        down.delegate = self
        down.maximumNumberOfTouches = 1
        view.addGestureRecognizer(down)
        downPan = down

        layoutContent()
        applyProgress(0)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutContent()
        if animator == nil { applyProgress(currentProgress) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didAppearOnce {
            didAppearOnce = true
            if !isInteracting, animator == nil, !isSettlingToDismiss { animateTo(1) }
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        traitCollection.userInterfaceStyle == .dark ? .lightContent : .darkContent
    }

    override func accessibilityPerformEscape() -> Bool {
        dismissWithZoom()
        return true
    }

    func dismissWithZoom() {
        guard !didNotifyDismissal, !isSettlingToDismiss else { return }
        animateTo(0)
    }

    func dismissImmediately() {
        animator?.stopAnimation(true)
        animator = nil
        isInteracting = false
        interactionScrollView = nil
        guard let presenter = presentingViewController else {
            notifyDismissed()
            return
        }
        presenter.dismiss(animated: false) { self.notifyDismissed() }
    }

    private func layoutContent() {
        backdrop.frame = view.bounds
        contentClip.frame = view.bounds
        hosting?.view.frame = contentClip.bounds
        hosting?.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let full = view.bounds
        let source = view.convert(sourceFrame, from: nil)
        let fallback = CGRect(x: full.minX + 16, y: full.midY - 80,
                              width: max(1, full.width - 32), height: 160)
        let target = source.width > 1 && source.height > 1 ? source : fallback
        guard full.width > 0, full.height > 0 else { return }
        let scaleX = max(0.01, target.width / full.width)
        let scaleY = max(0.01, target.height / full.height)
        sourceTransform = CGAffineTransform(
            a: scaleX, b: 0, c: 0, d: scaleY,
            tx: target.midX - full.midX, ty: target.midY - full.midY
        )
        sourceCornerRadius = PostRow.cornerRadius / max(0.01, min(scaleX, scaleY))
    }

    private func applyProgress(_ value: CGFloat) {
        let progress = min(1, max(0, value))
        currentProgress = progress
        backdrop.alpha = progress

        if UIAccessibility.isReduceMotionEnabled {
            contentClip.transform = .identity
            contentClip.alpha = progress
            contentClip.layer.cornerRadius = 0
            return
        }

        contentClip.alpha = 1
        contentClip.transform = CGAffineTransform(
            a: sourceTransform.a + (1 - sourceTransform.a) * progress,
            b: 0,
            c: 0,
            d: sourceTransform.d + (1 - sourceTransform.d) * progress,
            tx: sourceTransform.tx * (1 - progress),
            ty: sourceTransform.ty * (1 - progress)
        )
        contentClip.layer.cornerRadius = sourceCornerRadius * (1 - progress)
    }

    /// Stops the current animation at its visible fraction before a gesture or a new direction takes over.
    private func freezeAnimation() -> CGFloat {
        guard let animator else { return currentProgress }
        var progress = min(1, max(0, animator.fractionComplete))
        if let presentation = contentClip.layer.presentation() {
            if UIAccessibility.isReduceMotionEnabled {
                progress = CGFloat(presentation.opacity)
            } else {
                let transform = presentation.affineTransform()
                let widthRange = 1 - sourceTransform.a
                let heightRange = 1 - sourceTransform.d
                if abs(widthRange) > 0.001 {
                    progress = (transform.a - sourceTransform.a) / widthRange
                } else if abs(heightRange) > 0.001 {
                    progress = (transform.d - sourceTransform.d) / heightRange
                }
            }
        }
        progress = min(1, max(0, progress))
        animator.pauseAnimation()
        animator.stopAnimation(true)
        self.animator = nil
        applyProgress(progress)
        return progress
    }

    private func animateTo(_ target: CGFloat, velocity: CGFloat = 0) {
        let start = freezeAnimation()
        interactionScrollView = nil
        isSettlingToDismiss = target == 0
        let distance = abs(target - start)
        guard distance > 0.001 else {
            applyProgress(target)
            complete(target)
            return
        }

        let baseDuration: TimeInterval = UIAccessibility.isReduceMotionEnabled ? 0.20 : 0.38
        var duration = max(0.12, baseDuration * distance)
        if velocity > 0 {
            let travel = max(1, view.bounds.width)
            duration = min(duration, max(0.12, distance * travel / velocity))
        }

        let animator = UIViewPropertyAnimator(
            duration: duration,
            timingParameters: UICubicTimingParameters(animationCurve: .easeInOut)
        )
        self.animator = animator
        animator.addAnimations { [weak self] in self?.applyProgress(target) }
        animator.addCompletion { [weak self] position in
            guard let self, self.animator === animator else { return }
            self.animator = nil
            if position == .end { self.complete(target) }
        }
        animator.startAnimation()
    }

    private func complete(_ target: CGFloat) {
        currentProgress = target
        if target == 0 {
            guard let presenter = presentingViewController else {
                notifyDismissed()
                return
            }
            presenter.dismiss(animated: false) { self.notifyDismissed() }
        }
    }

    private func notifyDismissed() {
        guard !didNotifyDismissal else { return }
        didNotifyDismissal = true
        onDismiss?()
    }

    @objc private func handleEdgePan(_ gesture: UIScreenEdgePanGestureRecognizer) {
        let sign: CGFloat = edgePan?.edges == .left ? 1 : -1
        handleInteraction(
            gesture,
            translation: sign * gesture.translation(in: view).x,
            distance: view.bounds.width,
            velocity: sign * gesture.velocity(in: view).x
        )
    }

    @objc private func handleDownPan(_ gesture: UIPanGestureRecognizer) {
        handleInteraction(
            gesture,
            translation: gesture.translation(in: view).y,
            distance: view.bounds.height,
            velocity: gesture.velocity(in: view).y
        )
    }

    private func handleInteraction(_ gesture: UIGestureRecognizer, translation: CGFloat,
                                   distance: CGFloat, velocity: CGFloat) {
        switch gesture.state {
        case .began:
            isInteracting = true
            isSettlingToDismiss = false
            interactionStartProgress = freezeAnimation()
            interactionScrollView = readerScrollView()
            lockScrollAtTop()
        case .changed:
            let travel = max(1, distance)
            applyProgress(interactionStartProgress - translation / travel)
            lockScrollAtTop()
        case .ended:
            isInteracting = false
            interactionScrollView = nil
            let travel = max(1, distance)
            let projected = currentProgress - velocity / travel * 0.22
            animateTo(projected < 0.55 ? 0 : 1, velocity: max(0, velocity))
        case .cancelled, .failed:
            isInteracting = false
            interactionScrollView = nil
            animateTo(1)
        default:
            break
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard allowsDismissalGestures else { return false }
        guard gestureRecognizer === downPan, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: view)
        guard velocity.y > 0, velocity.y > abs(velocity.x) * 1.2 else { return false }
        guard let scroll = readerScrollView() else { return true }
        return scroll.contentOffset.y <= -scroll.adjustedContentInset.top + 1
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        gestureRecognizer === downPan && other === readerScrollView()?.panGestureRecognizer
    }

    private func readerScrollView() -> UIScrollView? {
        func search(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.isScrollEnabled,
               scroll.alwaysBounceVertical || scroll.contentSize.height > scroll.bounds.height + 1 {
                return scroll
            }
            for child in view.subviews {
                if let found = search(child) { return found }
            }
            return nil
        }
        guard let hosting else { return nil }
        return search(hosting.view)
    }

    private func lockScrollAtTop() {
        guard let scroll = interactionScrollView else { return }
        let top = -scroll.adjustedContentInset.top
        if scroll.contentOffset.y < top { scroll.contentOffset.y = top }
    }
}
