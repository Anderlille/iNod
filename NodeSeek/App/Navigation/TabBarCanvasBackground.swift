import SwiftUI
import UIKit

/// Paints the tab controller's own background with the page colour.
///
/// The strip around the floating tab bar belongs to the tab controller rather than to any page, so
/// it keeps the system background: white in light mode, black in dark. While a keyboard slides away
/// the pages take a few frames to grow into that strip, and the system colour shows through as a
/// flash. Carrying the canvas colour on the controller makes that strip read as part of the page.
struct TabBarCanvasBackground: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) { controller.apply() }

    static func dismantleUIViewController(_ controller: Controller, coordinator: Void) {
        controller.restore()
    }

    final class Controller: UIViewController {
        private weak var owner: UITabBarController?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        func apply() {
            guard let tabs = tabBarController else { return }
            owner = tabs
            tabs.view.backgroundColor = UIColor(Color.seekCanvas)
        }

        func restore() {
            owner?.view.backgroundColor = nil
        }
    }
}
