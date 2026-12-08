import SwiftUI

/// The iPhone's pull to refresh.
///
/// The system refresh control pushes the whole list down and leaves a tall empty band above it. Here the list
/// scrolls the way it always does, and a small green spinner rides inside the band the pull opens, turning in
/// step with the pull and spinning while the list loads. Long enough to refresh also gives a light tap, and the
/// refresh itself a heavier one.
struct PhonePullToRefresh: ViewModifier {
    let isRefreshing: Bool
    let isAtTop: Bool
    @Binding var isPulling: Bool
    @Binding var pullDistance: CGFloat
    let action: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far the bounce has pulled the list down from its resting top, in points.
    @State private var topGap: CGFloat = 0

    /// How far a pull must travel before letting go refreshes the list.
    static let triggerDistance: CGFloat = 72

    /// How much of that distance the current pull has travelled, `0...1`, for the badge's spinner angle.
    private var pullProgress: CGFloat {
        min(max(pullDistance / Self.triggerDistance, 0), 1)
    }

    /// True once the pull is long enough that letting go refreshes.
    private var isArmed: Bool {
        isPulling && pullDistance > Self.triggerDistance
    }

    /// Keeps the knob inside the empty band the pull opens above the first card, centred in it as it grows.
    /// While the refresh runs the list is back at rest, so the knob sits just under the top edge.
    private var badgeOffset: CGFloat {
        guard isPulling, !isRefreshing else { return 8 }
        return min(max((topGap - SeekRefreshBadge.diameter) / 2, 4), 56)
    }

    func body(content: Content) -> some View {
        if SeekDevice.isPhone {
            content
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    max(-geometry.contentOffset.y, 0)
                } action: { _, gap in
                    topGap = gap
                }
                .sensoryFeedback(trigger: isArmed) { wasArmed, armed in
                    // A light tap the moment the pull is long enough, so the reader knows to let go.
                    armed && !wasArmed ? .impact(weight: .light, intensity: 0.7) : nil
                }
                .sensoryFeedback(trigger: isRefreshing) { wasRefreshing, refreshing in
                    // The heavier tap lands when the refresh actually starts.
                    refreshing && !wasRefreshing ? .impact(weight: .medium, intensity: 0.8) : nil
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard isAtTop, value.translation.height > 0, !isRefreshing else {
                                // Anything but a downward pull at the top hands the list back to the scroll view.
                                if isPulling { isPulling = false; pullDistance = 0 }
                                return
                            }
                            isPulling = true
                            pullDistance = value.translation.height
                        }
                        .onEnded { _ in
                            let shouldRefresh = isPulling && pullDistance > Self.triggerDistance
                            isPulling = false
                            pullDistance = 0
                            if shouldRefresh { Task { await action() } }
                        }
                )
                .task(id: pullDistance) {
                    // A drag the system takes over never reports its end, so free the list if the pull goes quiet.
                    guard isPulling else { return }
                    try? await Task.sleep(for: .seconds(5))
                    guard !Task.isCancelled, isPulling else { return }
                    isPulling = false
                    pullDistance = 0
                }
                .overlay(alignment: .top) {
                    if isRefreshing || (isPulling && pullDistance > 16) {
                        // The knob sits in the gap the pull opens, fills with the pull, then spins while loading.
                        SeekRefreshBadge(progress: isRefreshing ? 1 : pullProgress, isRefreshing: isRefreshing)
                            .offset(y: badgeOffset)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isRefreshing)
        } else {
            content
        }
    }
}

/// Keeps the system refresh control only where the custom pull does not replace it.
struct OptionalSystemRefresh: ViewModifier {
    let isEnabled: Bool
    /// `refreshable` wants a sendable action, so the closure is typed the same way it expects.
    let action: @Sendable () async -> Void

    func body(content: Content) -> some View {
        if isEnabled {
            content.refreshable(action: action)
        } else {
            content
        }
    }
}
