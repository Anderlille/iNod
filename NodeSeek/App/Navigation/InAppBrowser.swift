import SwiftUI

#if !targetEnvironment(macCatalyst)
import SafariServices

/// A link opened inside the app. Safari's own reader keeps the system's light or dark appearance.
struct InAppBrowser: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) { }
}
#endif

/// A link waiting to open in the in-app browser.
struct BrowserLink: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Presents the in-app browser on the platforms that have one.
struct InAppBrowserHost: View {
    let url: URL

    var body: some View {
        #if !targetEnvironment(macCatalyst)
        InAppBrowser(url: url)
        #else
        Color.clear
        #endif
    }
}
