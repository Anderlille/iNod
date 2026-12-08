import SwiftUI
import UIKit

/// Keeps the root tab bar in sync with the feed's card-zoom transition.
///
/// This controller lives in the feed root's background, so `viewWillAppear` / `viewWillDisappear`
/// fire exactly when a zoomed post covers the root and when the root comes back. The restore path
/// deliberately does NOT inspect the transition's from/to: on a fast open-then-back the coordinator
/// can still describe the earlier push (from = root, to = post), so a direction check fails and the
/// bar stays hidden until `viewDidAppear` — which shows up as a one-second gap and a stall.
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
            restoreTabBar(animated: animated)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            // Last-resort backstop: after the transition settles, never leave the root without a bar.
            guard let navigation = navigationController,
                  navigation.topViewController === navigation.viewControllers.first,
                  let tabs = navigation.tabBarController,
                  tabs.isTabBarHidden else { return }
            tabs.setTabBarHidden(false, animated: false)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            hideTabBar(animated: animated)
        }

        /// The root is coming back — restore its tab bar. Whether a bar was hidden is the only
        /// question; the coordinator's direction is unreliable during a fast reversed push.
        private func restoreTabBar(animated: Bool) {
            guard let navigation = navigationController,
                  let tabs = navigation.tabBarController,
                  tabs.isTabBarHidden else { return }
            let animatesBar = animated && !UIAccessibility.isReduceMotionEnabled

            if let transition = navigation.transitionCoordinator, transition.isInteractive {
                // Swipe-back: reveal as the card shrinks, but keep it hidden if the gesture cancels.
                transition.notifyWhenInteractionChanges { [weak tabs] context in
                    guard !context.isCancelled, let tabs, tabs.isTabBarHidden else { return }
                    tabs.setTabBarHidden(false, animated: animatesBar)
                }
            } else {
                // Tap-back, or a push reversed before it finished. Restore immediately so the
                // interrupted zoom never waits on a tab bar stuck in the hidden state.
                tabs.setTabBarHidden(false, animated: animatesBar)
            }
        }

        /// Only the card-zoom push owns the tab bar; ordinary pushes use SwiftUI's toolbarVisibility.
        private func hideTabBar(animated: Bool) {
            guard let navigation = navigationController,
                  let tabs = navigation.tabBarController,
                  !tabs.isTabBarHidden,
                  let transition = navigation.transitionCoordinator,
                  let to = transition.viewController(forKey: .to),
                  to.preferredTransition != nil else { return }
            tabs.setTabBarHidden(true, animated: animated && !UIAccessibility.isReduceMotionEnabled)
        }
    }
}
