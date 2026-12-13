import SwiftUI
import UIKit

/// Keep the observer alive for the entire push, including interactive returns.
struct ThreadTransitionObserver: UIViewControllerRepresentable {
    let onReady: @MainActor (Bool) -> Void
    let onQuickReturn: (@MainActor () -> Void)?

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.onReady = onReady
        controller.onQuickReturn = onQuickReturn
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onReady = onReady
        controller.onQuickReturn = onQuickReturn
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: Void) {
        controller.stopObservingEdge()
        controller.removeQuickEdge()
        controller.onQuickReturn = nil
        controller.onReady = nil
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var onReady: (@MainActor (Bool) -> Void)?
        var onQuickReturn: (@MainActor () -> Void)?
        private var revision = 0
        private var appearing = false
        private var appeared = false
        private var transitioning = false
        private weak var edge: UIGestureRecognizer?
        private var quickEdge: UIScreenEdgePanGestureRecognizer?
        private weak var destination: UIViewController?

        // Only compete with pans during the initial push from the feed.
        // Never change the navigation controller's own gesture delegates.
        private func installQuickEdge(_ coordinator: any UIViewControllerTransitionCoordinator) {
            guard onQuickReturn != nil, let nav = navigationController, let window = nav.viewIfLoaded?.window,
                  !coordinator.isInteractive, nav.viewControllers.count == 2,
                  coordinator.viewController(forKey: .from) === nav.viewControllers.first,
                  let target = coordinator.viewController(forKey: .to),
                  target === nav.topViewController else { return }
            destination = target
            let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(quickSwipe(_:)))
            pan.edges = .left
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            quickEdge = pan
            window.addGestureRecognizer(pan)
            ThreadReturnTrace.record("quick edge armed")
        }

        func removeQuickEdge() {
            guard let pan = quickEdge else { return }
            quickEdge = nil
            destination = nil
            pan.delegate = nil
            pan.view?.removeGestureRecognizer(pan)
        }

        private var canReturn: Bool {
            guard appearing, let nav = navigationController, let destination,
                  nav.topViewController === destination, nav.presentedViewController == nil,
                  !destination.isMovingFromParent, nav.transitionCoordinator?.isInteractive != true
            else { return false }
            return true
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            gesture === quickEdge && transitioning && canReturn && touch.location(in: gesture.view).x <= 32
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let pan = quickEdge, gesture === pan, transitioning, canReturn else { return false }
            let velocity = pan.velocity(in: pan.view)
            return velocity.x > abs(velocity.y)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            gesture === quickEdge && transitioning && other is UIPanGestureRecognizer
        }

        @objc private func quickSwipe(_ pan: UIScreenEdgePanGestureRecognizer) {
            guard pan === quickEdge else { return }
            switch pan.state {
            case .began:
                ThreadReturnTrace.record("quick edge began")
            case .ended:
                let delta = pan.translation(in: pan.view)
                let speed = pan.velocity(in: pan.view).x
                let commit = delta.x > abs(delta.y) && speed > -100 &&
                    (delta.x >= 64 || (delta.x >= 24 && speed >= 450))
                if commit && canReturn {
                    ThreadReturnTrace.record("quick edge dismiss")
                    removeQuickEdge()
                    onQuickReturn?()
                } else {
                    ThreadReturnTrace.record("quick edge reversed")
                    if !transitioning { removeQuickEdge() }
                }
            case .cancelled, .failed:
                if !transitioning { removeQuickEdge() }
            default: break
            }
        }

        func stopObservingEdge() {
            edge?.removeTarget(self, action: #selector(edgeChanged(_:)))
            edge = nil
        }

        @objc private func edgeChanged(_ gesture: UIGestureRecognizer) {
            switch gesture.state {
            case .began:
                ThreadReturnTrace.record("edge began appeared=\(appeared) pending=\(transitioning)")
                ThreadReturnTrace.observe(navigationController)
            case .ended:
                ThreadReturnTrace.record("edge ended")
            case .cancelled, .failed:
                ThreadReturnTrace.record("edge cancelled")
            default: break
            }
        }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            ThreadReturnTrace.record("thread appearing")
            ThreadReturnTrace.observe(navigationController)
            stopObservingEdge()
            removeQuickEdge()
            edge = navigationController?.interactivePopGestureRecognizer
            edge?.addTarget(self, action: #selector(edgeChanged(_:)))
            ThreadReturnTrace.record("edge observer attached=\(edge != nil)")
            revision += 1
            appearing = true
            appeared = false
            transitioning = false
            guard let coordinator = transitionCoordinator else { return }
            let current = revision
            transitioning = true
            let registered = coordinator.animate(alongsideTransition: nil) { [weak self] context in
                ThreadReturnTrace.record("appearance transition completed cancelled=\(context.isCancelled)")
                guard let self, self.revision == current else { return }
                self.transitioning = false
                if self.quickEdge?.state != .began && self.quickEdge?.state != .changed {
                    self.removeQuickEdge()
                }
                self.resumeIfVisible()
            }
            if registered { installQuickEdge(coordinator) }
            else { transitioning = false }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            ThreadReturnTrace.record("thread didAppear pending=\(transitioning)")
            appeared = true
            resumeIfVisible()
        }

        private func resumeIfVisible() {
            guard appearing, appeared, !transitioning, view.window != nil else { return }
            if let navigation = navigationController {
                var screen: UIViewController = self
                while let parent = screen.parent, parent !== navigation { screen = parent }
                guard navigation.topViewController === screen else { return }
            }
            ThreadReturnTrace.record("thread ready")
            onReady?(true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            removeQuickEdge()
            ThreadReturnTrace.record("thread leaving")
            ThreadReturnTrace.observe(navigationController)
            if let coordinator = transitionCoordinator {
                ThreadReturnTrace.record("leaving interactive=\(coordinator.isInteractive)")
                coordinator.notifyWhenInteractionChanges { context in
                    ThreadReturnTrace.record("interaction changed cancelled=\(context.isCancelled)")
                }
            }
            // A late push completion must never reopen a thread already being popped.
            revision += 1
            appearing = false
            onReady?(false)
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            ThreadReturnTrace.record("thread didDisappear")
            stopObservingEdge()
        }
    }
}
