import NodeSeekClient
import NodeSeekCore
import SwiftUI
import UIKit

/// Own only the transition from a feed card to its reader. UIKit handles
/// presentation, interactive dismissal and cancellation; the feed stays at root.
@MainActor
final class FeedZoomPresenter {
    private let cards = NSHashTable<Card>.weakObjects()
    private weak var reader: UIViewController?
    private weak var session: Session?

    final class Card: UIView {
        var postID: Int?
    }

    struct Source: UIViewRepresentable {
        let presenter: FeedZoomPresenter
        let postID: Int

        func makeUIView(context: Context) -> Card {
            let card = Card()
            card.isUserInteractionEnabled = false
            card.layer.cornerRadius = PostRow.cornerRadius
            card.layer.cornerCurve = .continuous
            card.clipsToBounds = true
            return card
        }

        func updateUIView(_ card: Card, context: Context) {
            card.postID = postID
            presenter.cards.add(card)
        }

        static func dismantleUIView(_ card: Card, coordinator: ()) {
            card.postID = nil
        }
    }

    @MainActor @Observable
    fileprivate final class Session {
        var path = NavigationPath()
        var recoveryID: Int
        init(recoveryID: Int) { self.recoveryID = recoveryID }
    }

    private struct Reader: View {
        let post: PostSummary
        @Bindable var session: Session
        let close: () -> Void

        var body: some View {
            ForumNavigationStack(path: $session.path) {
                ThreadView(post: post, usesZoomTransition: true, dismissReader: close)
            }
            .environment(\.readRecoveryID, session.recoveryID)
            .background(Color.seekCanvas)
        }
    }

    private func visibleCard(_ id: Int) -> Card? {
        cards.allObjects.first { card in
            guard card.postID == id, let window = card.window, !card.bounds.isEmpty else { return false }
            return window.bounds.intersects(card.convert(card.bounds, to: window))
        }
    }

    func present(_ post: PostSummary, account: AccountSession, recoveryID: Int,
                 refresh: PageRefreshController?, colorScheme: ColorScheme,
                 dynamicType: DynamicTypeSize) -> Bool {
        if reader?.presentingViewController != nil { return true }
        guard let card = visibleCard(post.id) else {
            ThreadReturnTrace.record("UIKit fallback: no visible card")
            return false
        }
        var responder: UIResponder? = card
        while let current = responder, !(current is UINavigationController) { responder = current.next }
        guard let navigation = responder as? UINavigationController,
              navigation.topViewController === navigation.viewControllers.first,
              let owner = navigation.tabBarController, owner.presentedViewController == nil else {
            ThreadReturnTrace.record("UIKit fallback: presenter unavailable")
            return false
        }

        let session = Session(recoveryID: recoveryID)
        let content = Reader(post: post, session: session) { [weak self, weak session] in
            guard let self, let session, self.session === session else { return }
            self.reader?.dismiss(animated: true)
        }
        .environment(account)
        .environment(\.pageRefresh, refresh)
        .dynamicTypeSize(dynamicType)
        .preferredColorScheme(colorScheme)
        let host = UIHostingController(rootView: content)
        host.modalPresentationStyle = .fullScreen
        let options = UIViewController.Transition.ZoomOptions()
        options.interactiveDismissShouldBegin = { [weak session] _ in
            // Nested pages own their own back swipe.
            session?.path.isEmpty == true
        }
        host.preferredTransition = .zoom(options: options) { [weak self, weak card, id = post.id] _ in
            // A recycled row may now represent a different post.
            if let current = self?.visibleCard(id) { return current }
            return card?.postID == id ? card : nil
        }
        self.session = session
        reader = host
        ThreadReturnTrace.record("UIKit Zoom present")
        ThreadReturnTrace.observeModal(host, from: navigation)
        owner.present(host, animated: true)
        return true
    }

    func updateRecovery(_ id: Int) {
        session?.recoveryID = id
    }

    func closeForAccountChange() {
        reader?.presentingViewController?.dismiss(animated: false)
    }
}
