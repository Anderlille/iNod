import SwiftUI
import UIKit

/// Keep the observer alive for the entire push, including interactive returns.
struct ThreadTransitionObserver: UIViewControllerRepresentable {
    let onReady: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.onReady = onReady
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onReady = onReady
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: Void) {
        controller.stopObservingEdge()
        controller.onReady = nil
    }

    final class Controller: UIViewController {
        var onReady: (@MainActor (Bool) -> Void)?
        private var revision = 0
        private var appearing = false
        private var appeared = false
        private var transitioning = false
        private weak var edge: UIGestureRecognizer?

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
                self.resumeIfVisible()
            }
            if !registered { transitioning = false }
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
