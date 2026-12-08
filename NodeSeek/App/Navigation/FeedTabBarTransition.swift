import SwiftUI
import UIKit

struct FeedTabBarTransition: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { }

    final class Controller: UIViewController {
        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            diagnostic("willAppear animated=\(animated)")
            updateTabBar(hidesBar: false, animated: animated)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            diagnostic("didAppear animated=\(animated)")
            // Restore the bar if the transition left it hidden when the feed returned.
            guard let navigation = navigationController,
                  let root = navigation.viewControllers.first,
                  navigation.topViewController === root,
                  let tabs = navigation.tabBarController,
                  tabs.isTabBarHidden else { return }
            diagnostic("didAppear.restore")
            tabs.setTabBarHidden(false, animated: false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            diagnostic("willDisappear animated=\(animated)")
            updateTabBar(hidesBar: true, animated: animated)
        }

        private func updateTabBar(hidesBar: Bool, animated: Bool) {
            diagnostic(hidesBar ? "update.hide" : "update.restore")
            guard let navigation = navigationController,
                  let transition = navigation.transitionCoordinator,
                  let root = navigation.viewControllers.first,
                  let from = transition.viewController(forKey: .from),
                  let to = transition.viewController(forKey: .to),
                  let tabs = navigation.tabBarController else {
                diagnostic("update.skip")
                return
            }

            // A quick edge return can finish with the root on top while the coordinator still
            // describes the interrupted zoom push. Trust the actual navigation state and restore
            // without starting another animation; the regular direction check can never match here.
            let interruptedPushRestore = !hidesBar && !transition.isInteractive
                && navigation.topViewController === root && from === root && to !== root
                && to.preferredTransition != nil
            if interruptedPushRestore {
                diagnostic("interruptedPush.restore", transition: transition)
                if tabs.isTabBarHidden { tabs.setTabBarHidden(false, animated: false) }
                diagnostic("interruptedPush.restored", transition: transition)
                return
            }

            guard (hidesBar ? from : to) === root,
                  (hidesBar ? to : from).preferredTransition != nil else {
                diagnostic("update.skip")
                return
            }

            let animatesBar = animated && !UIAccessibility.isReduceMotionEnabled
            if !hidesBar && transition.isInteractive {
                // Reveal the tab bar as the card shrinks away after the gesture commits.
                transition.notifyWhenInteractionChanges { [weak self, weak tabs] context in
                    self?.diagnostic("interactionChanged cancelled=\(context.isCancelled)", transition: transition)
                    guard !context.isCancelled, let tabs, tabs.isTabBarHidden else { return }
                    self?.diagnostic("interactionChanged.restore", transition: transition)
                    tabs.setTabBarHidden(false, animated: animatesBar)
                }
            } else if tabs.isTabBarHidden != hidesBar {
                diagnostic("apply hidden=\(hidesBar) animated=\(animatesBar)", transition: transition)
                tabs.setTabBarHidden(hidesBar, animated: animatesBar)
            }
        }

        /// Temporary on-device tracing for the quick interactive zoom return. No content or account data is logged.
        private func diagnostic(_ event: String, transition: UIViewControllerTransitionCoordinator? = nil) {
            let navigation = navigationController
            let coordinator = transition ?? navigation?.transitionCoordinator
            let root = navigation?.viewControllers.first
            let from = coordinator?.viewController(forKey: .from)
            let to = coordinator?.viewController(forKey: .to)
            let fromIsRoot = from != nil && from === root
            let toIsRoot = to != nil && to === root
            let topIsRoot = navigation?.topViewController != nil && navigation?.topViewController === root
            let hidden = navigation?.tabBarController?.isTabBarHidden
            let barHidden = navigation?.tabBarController?.tabBar.isHidden
            let interactive = coordinator?.isInteractive
            let gesture = navigation?.interactivePopGestureRecognizer?.state.rawValue
            let fromZoom = from?.preferredTransition != nil
            let toZoom = to?.preferredTransition != nil
            let time = String(format: "%.3f", ProcessInfo.processInfo.systemUptime)
            let line = "ZoomDiag \(time) \(event) hidden=\(String(describing: hidden)) barHidden=\(String(describing: barHidden)) interactive=\(String(describing: interactive)) gesture=\(String(describing: gesture)) fromRoot=\(fromIsRoot) toRoot=\(toIsRoot) fromZoom=\(fromZoom) toZoom=\(toZoom) topRoot=\(topIsRoot)"
            ZoomDiagnosticLog.record(line)
            #if DEBUG
            print(line)
            #endif
        }
    }
}
