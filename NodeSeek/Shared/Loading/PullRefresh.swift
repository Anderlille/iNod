import SwiftUI
import UIKit

/// Shared numbers for the custom pull-to-refresh, so every page puts its ring in the same place.
enum PullRefreshMetrics {
    /// The ring's centre, measured down from the top safe area of the window.
    ///
    /// The feed's filter bar stands 64 points tall and the pinned strip's centre sits another 6 + 11
    /// below it, which puts that centre at 81. The ring is drawn once at the root of the app with this
    /// offset, so it shows at the same height whichever page is pulled — the notifications page has a
    /// taller header, and the ring deliberately sits over it rather than following the list.
    static let centerOffset: CGFloat = 81
    /// The disc's diameter, measured off the reference screenshot: 74 pixels at 3x.
    static let diameter: CGFloat = 25
    /// How far the finger travels before releasing refreshes.
    static let threshold: CGFloat = 72
}

/// The one ring the whole app draws.
///
/// A page only reports how far it has been pulled; the ring lives above every page so it can sit at a
/// single screen position. The notifications page clips its lists, so a ring drawn inside them could
/// never reach the height the feed uses.
@MainActor @Observable
final class PullRefreshCoordinator {
    static let shared = PullRefreshCoordinator()

    /// How far the pull has come: 0 before it starts, 1 once releasing would refresh.
    var pull: CGFloat = 0
    var isRefreshing = false
}

extension View {
    /// Turns pull-to-refresh into a report to `PullRefreshCoordinator`: the list stays where it is and
    /// the ring is drawn at the root of the app instead.
    func pullRefreshGesture(action: @escaping @MainActor () async -> Void) -> some View {
        modifier(PullRefreshModifier(action: action))
    }
}

private struct PullRefreshModifier: ViewModifier {
    let action: @MainActor () async -> Void
    private let coordinator = PullRefreshCoordinator.shared

    @State private var isAtTop = true
    @State private var isDragging = false
    /// Bumped when a release asks for a refresh; `.task(id:)` then runs the work on the main actor.
    @State private var refreshToken = 0
    @State private var thresholdHits = 0

    func body(content: Content) -> some View {
        let pullGesture = DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !coordinator.isRefreshing, isAtTop else { return }
                let distance = value.translation.height
                // Only a mostly downward drag pulls: row swipes and the notifications page's
                // horizontal paging must not show the ring.
                guard distance > 0, distance > abs(value.translation.width) else { return }
                isDragging = true
                let next = min(1, distance / PullRefreshMetrics.threshold)
                // One tick as the pull crosses the point where letting go would refresh. Nothing on
                // completion: the ring stopping is the only signal the reader asked for.
                if next >= 1, coordinator.pull < 1 { thresholdHits += 1 }
                coordinator.pull = next
            }
            .onEnded { _ in
                guard isDragging else { return }
                isDragging = false
                if coordinator.pull >= 1 {
                    coordinator.isRefreshing = true
                    coordinator.pull = 1
                    refreshToken += 1
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { coordinator.pull = 0 }
                }
            }

        return content
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // At rest the offset equals the negative of the top inset; allow a point of slack.
                geometry.contentOffset.y <= -geometry.contentInsets.top + 1
            } action: { _, atTop in
                isAtTop = atTop
            }
            .simultaneousGesture(pullGesture)
            .sensoryFeedback(.impact(weight: .medium), trigger: thresholdHits)
            .task(id: refreshToken) {
                guard refreshToken > 0 else { return }
                await action()
                withAnimation(.easeOut(duration: 0.25)) {
                    coordinator.isRefreshing = false
                    coordinator.pull = 0
                }
            }
    }
}

/// Switches off the bounce of the scroll view it ends up in.
///
/// The bounce is what drags the list down with a pull; turning it off keeps the posts where they are.
/// The view has to live inside the scroll view to reach it, so it rides in a list row's background.
final class BounceDisablingView: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        disableBounce()
    }

    func disableBounce() {
        #if !targetEnvironment(macCatalyst)
        guard let scrollView = enclosingScrollView else { return }
        scrollView.bounces = false
        scrollView.alwaysBounceVertical = false
        #endif
    }

    private var enclosingScrollView: UIScrollView? {
        var view = superview
        while let current = view {
            if let scrollView = current as? UIScrollView { return scrollView }
            view = current.superview
        }
        return nil
    }
}

struct ScrollBounceDisabler: UIViewRepresentable {
    func makeUIView(context: Context) -> BounceDisablingView {
        let view = BounceDisablingView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: BounceDisablingView, context: Context) {
        uiView.disableBounce()
    }
}

extension View {
    /// Row background that keeps a list row clear while switching the list's bounce off.
    ///
    /// A row of its own would pick up the list's minimum row height and push the content down, so the
    /// disabler rides along in a background that was already there.
    func disablesListBounce() -> some View {
        background(ScrollBounceDisabler())
    }
}
