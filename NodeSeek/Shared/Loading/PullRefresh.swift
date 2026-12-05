import SwiftUI
import UIKit

/// Shared numbers for the custom pull-to-refresh, so every page puts its ring in the same place.
enum PullRefreshMetrics {
    /// The ring's centre, measured down from the top safe area.
    ///
    /// The community feed's pinned strip sits 6 points below the safe area and stands 22 points tall,
    /// which puts its centre at 17. The notifications page reuses the same value on purpose: the ring
    /// shows up at the same height on the phone even though that page's header is taller.
    static let centerOffset: CGFloat = 17
    static let diameter: CGFloat = 22
    /// How far the finger travels before releasing refreshes.
    static let threshold: CGFloat = 72
}

extension View {
    /// Replaces the system pull-to-refresh with a ring pinned to `PullRefreshMetrics.centerOffset`
    /// while the list underneath stays where it is.
    func pullRefreshRing(action: @escaping @MainActor () async -> Void) -> some View {
        modifier(PullRefreshModifier(action: action))
    }
}

private struct PullRefreshModifier: ViewModifier {
    let action: @MainActor () async -> Void

    @State private var topInset: CGFloat = 0
    @State private var isAtTop = true
    @State private var pull: CGFloat = 0
    @State private var isDragging = false
    @State private var isRefreshing = false
    /// Bumped when a release asks for a refresh; `.task(id:)` then runs the work on the main actor.
    @State private var refreshToken = 0
    @State private var thresholdHits = 0
    @State private var completions = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { topInset = $0 }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                // At rest the offset equals the negative of the top inset; allow a point of slack.
                geometry.contentOffset.y <= -geometry.contentInsets.top + 1
            } action: { _, atTop in
                isAtTop = atTop
            }
            .simultaneousGesture(pullGesture)
            .overlay(alignment: .top) {
                PullRefreshRing(progress: pull, isRefreshing: isRefreshing)
                    .padding(.top, topInset + PullRefreshMetrics.centerOffset - PullRefreshMetrics.diameter / 2)
                    .allowsHitTesting(false)
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: thresholdHits)
            .sensoryFeedback(.success, trigger: completions)
            .task(id: refreshToken) {
                guard refreshToken > 0 else { return }
                await action()
                completions += 1
                withAnimation(.easeOut(duration: 0.25)) {
                    isRefreshing = false
                    pull = 0
                }
            }
    }

    private var pullGesture: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !isRefreshing, isAtTop else { return }
                let distance = value.translation.height
                // Only a mostly downward drag pulls: row swipes and the notifications page's
                // horizontal paging must not show the ring.
                guard distance > 0, distance > abs(value.translation.width) else { return }
                isDragging = true
                let next = min(1, distance / PullRefreshMetrics.threshold)
                // One tick as the pull crosses the point where letting go would refresh.
                if next >= 1, pull < 1 { thresholdHits += 1 }
                pull = next
            }
            .onEnded { _ in
                guard isDragging else { return }
                isDragging = false
                if pull >= 1 {
                    isRefreshing = true
                    pull = 1
                    refreshToken += 1
                } else {
                    withAnimation(.easeOut(duration: 0.2)) { pull = 0 }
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
