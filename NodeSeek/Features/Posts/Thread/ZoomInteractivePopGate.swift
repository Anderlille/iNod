import SwiftUI
import UIKit

/// Prevents an edge swipe from reversing a zoom push before that push has finished.
/// The gate lasts only until the reader appears; tapping Back and swiping down are unchanged.
struct ZoomInteractivePopGate: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { }

    static func dismantleUIViewController(_ controller: Controller, coordinator: Void) {
        controller.restoreGesture()
    }

    final class Controller: UIViewController {
        private weak var navigation: UINavigationController?
        private var disabledGesture = false

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            guard let navigation = navigationController,
                  let gesture = navigation.interactivePopGestureRecognizer,
                  gesture.isEnabled else { return }
            self.navigation = navigation
            gesture.isEnabled = false
            disabledGesture = true
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            restoreGesture()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            restoreGesture()
        }

        func restoreGesture() {
            guard disabledGesture else { return }
            navigation?.interactivePopGestureRecognizer?.isEnabled = true
            disabledGesture = false
        }
    }
}
