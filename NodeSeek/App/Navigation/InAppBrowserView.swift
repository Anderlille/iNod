import NodeSeekClient
import SwiftUI
import WebKit

/// A page opened inside the app.
///
/// It shares the app's cookies, so a site the reader already signed in to stays signed in here, and signing in
/// to the forum inside this browser updates the app's own account.
struct InAppBrowserView: View {
    let url: URL
    var title: String?
    @State private var page = SitePage.make()
    @Environment(\.dismiss) private var dismiss
    @Environment(AccountSession.self) private var account

    private var host: String { page.url?.host() ?? url.host() ?? "" }

    var body: some View {
        NavigationStack {
            WebView(page)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .overlay(alignment: .top) {
                    if page.isLoading { ProgressView(value: page.estimatedProgress).tint(.seekGreen) }
                }
                .navigationTitle(title ?? host)
                .navigationSubtitle(host)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("在浏览器中打开", image: .inkOpenExternal) { Browser.open(page.url ?? url) }
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("后退", image: .inkBack) { goBack() }
                            .disabled(page.backForwardList.backList.isEmpty)
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("前进", image: .inkNext) { goForward() }
                            .disabled(page.backForwardList.forwardList.isEmpty)
                    }
                    ToolbarItem(placement: .bottomBar) {
                        Button("重新加载", image: .inkReloadPage) { page.reload() }
                    }
                }
                .task { page.load(url) }
                .onChange(of: page.isLoading) { _, loading in
                    // Only the forum's own pages answer the readiness script; every other host is left alone.
                    if !loading { Task { await account.synchronize(from: page) } }
                }
        }
    }

    private func goBack() {
        // The list runs oldest first, so the page just left is its last item.
        guard let item = page.backForwardList.backList.last else { return }
        page.load(item)
    }

    private func goForward() {
        // The list starts at the page just ahead.
        guard let item = page.backForwardList.forwardList.first else { return }
        page.load(item)
    }
}

extension View {
    /// Presents `url` in the app's own browser; setting the binding back to nil closes it.
    func inAppBrowser(_ url: Binding<URL?>) -> some View {
        sheet(isPresented: Binding(get: { url.wrappedValue != nil }, set: { if !$0 { url.wrappedValue = nil } })) {
            if let target = url.wrappedValue {
                InAppBrowserView(url: target)
            }
        }
    }
}
