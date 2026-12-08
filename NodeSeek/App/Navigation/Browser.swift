import NodeSeekClient
import SafariServices
import SwiftUI
import UIKit

/// Opens pages inside the app, in Safari's own browser view.
///
/// `openURL` won't do for the site's own pages: inside a forum stack it shows a forum link as a native page.
/// Every place that used to hand a URL to Safari now shows the in-app Safari view instead, so reading a page never
/// leaves the app. UI tests keep a debug hook that forwards the URL to a local server, so they can still check
/// which page a row would open.
@MainActor
enum Browser {
    static func open(_ url: URL) {
        #if DEBUG
        if UITestNetwork.isActive {
            guard let port = UInt16(exactly: UserDefaults.standard.integer(forKey: "uiTestBrowserPort")), port > 0 else { return }
            let local = URL(string: "http://127.0.0.1:\(port)/")!
            UIApplication.shared.open(local.appending(queryItems: [URLQueryItem(name: "url", value: url.absoluteString)]))
            return
        }
        #endif
        SafariBrowser.present(url)
    }
}

/// Puts an `SFSafariViewController` over the app's window and keeps its delegate alive until it closes.
@MainActor
enum SafariBrowser {
    private static var presenters: [ObjectIdentifier: Presenter] = [:]

    static func present(_ url: URL, onFinish: @escaping @MainActor () -> Void = {}) {
        guard let host = topViewController(),
              !(host.presentedViewController is SFSafariViewController) else { return }

        let configuration = SFSafariViewController.Configuration()
        configuration.barCollapsingEnabled = true

        let browser = SFSafariViewController(url: url, configuration: configuration)
        browser.dismissButtonStyle = .done
        browser.preferredControlTintColor = UIColor(Color.seekGreen)
        // A card the reader can drag down to dismiss, with Safari's own collapsing bars, instead of a full-page takeover.
        browser.modalPresentationStyle = .pageSheet

        let presenter = Presenter(onFinish: onFinish)
        browser.delegate = presenter
        presenters[ObjectIdentifier(browser)] = presenter
        host.present(browser, animated: true)
    }

    fileprivate static func finish(_ browser: SFSafariViewController) {
        // Self-healing: a browser that went away without this callback leaves only a small entry behind.
        presenters[ObjectIdentifier(browser)] = nil
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var controller = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }

    /// `SFSafariViewController` holds its delegate weakly, so the presenter is kept in `presenters` meanwhile.
    private final class Presenter: NSObject, SFSafariViewControllerDelegate {
        private let onFinish: @MainActor () -> Void

        init(onFinish: @escaping @MainActor () -> Void) {
            self.onFinish = onFinish
        }

        func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            // Safari calls this on the main thread, which the delegate protocol does not say in its signature.
            // Copy the callback first: capturing `self` inside the isolated closure would send this non-Sendable
            // presenter across the actor boundary.
            let finish = onFinish
            MainActor.assumeIsolated {
                SafariBrowser.finish(controller)
                finish()
            }
        }
    }
}
