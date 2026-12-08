import NodeSeekClient
import SwiftUI

/// Opens pages in the app's Safari view, and reports when the reader closes it.
///
/// Safari's view brings the chrome readers already know — address field, reader, share sheet, reload, open in
/// Safari — and the system handles page compatibility, so nothing needs maintaining for each new site.
///
/// It keeps Safari's cookie store instead of the app's WebKit session, so a forum login made here belongs to
/// Safari rather than to the app. Pages opened from a post are usually read-only anyway; the forum's own sign-in,
/// captcha and two-factor steps still run through the app's own session in `WebsiteView`.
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
