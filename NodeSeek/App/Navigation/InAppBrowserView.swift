import SafariServices
import SwiftUI
import UIKit

/// Opens pages in Safari's own in-app browser.
///
/// Safari's view brings the chrome readers already know — address field, reader, share sheet, reload, open in
/// Safari — and the system handles page compatibility, so nothing needs maintaining for each new site.
///
/// It keeps Safari's cookie store instead of the app's WebKit session, so a forum login made here belongs to
/// Safari rather than to the app. Pages opened from a post are usually read-only anyway; the forum's own sign-in
/// still runs through the app's session elsewhere.
///
/// It is presented as a real modal rather than inside a SwiftUI sheet, so Safari's Done button and its edge
/// swipe close it the same way they do in every other app.
struct InAppBrowser: ViewModifier {
    @Binding var url: URL?
    @Environment(AccountSession.self) private var account

    func body(content: Content) -> some View {
        content.onChange(of: url, initial: true) { _, target in
            guard let target else { return }
            let isForum = Self.isForum(target)
            SafariBrowser.present(target) {
                url = nil
                // Safari keeps its own cookies, so re-read the account: nothing here signs the app in or out.
                if isForum { Task { await account.refresh(force: true) } }
            }
        }
    }

    /// Hosts whose pages are part of the forum, and therefore worth re-checking the account after.
    private static func isForum(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        return host.hasSuffix("nodeseek.com") || host == "seek.li" || host.hasSuffix(".seek.li")
    }
}

extension View {
    /// Presents `url` in Safari's browser; setting the binding back to nil closes it.
    func inAppBrowser(_ url: Binding<URL?>) -> some View {
        modifier(InAppBrowser(url: url))
    }
}

/// Puts an `SFSafariViewController` over the app's window and keeps its delegate alive until it closes.
@MainActor
private enum SafariBrowser {
    private static var presenters: [ObjectIdentifier: Presenter] = [:]

    static func present(_ url: URL, onFinish: @escaping @MainActor () -> Void) {
        guard let host = topViewController(),
              !(host.presentedViewController is SFSafariViewController) else { return }

        let configuration = SFSafariViewController.Configuration()
        configuration.barCollapsingEnabled = true

        let browser = SFSafariViewController(url: url, configuration: configuration)
        browser.dismissButtonStyle = .done
        browser.preferredControlTintColor = UIColor(Color.seekGreen)
        browser.modalPresentationStyle = .fullScreen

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
            MainActor.assumeIsolated {
                SafariBrowser.finish(controller)
                onFinish()
            }
        }
    }
}
