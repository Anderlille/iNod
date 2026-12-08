import SwiftUI

/// The iPhone's pull to refresh.
///
/// The system refresh control pushes the whole list down and leaves a tall empty band above it. Here the list
/// scrolls the way it always does, and a small ring above the first card fills with the pull, turns green when the
/// pull is long enough, then spins while the list loads. Long enough to refresh also gives a light tap, and the
/// refresh itself a heavier one.
struct PhonePullToRefresh: ViewModifier {
    let isRefreshing: Bool
    let isAtTop: Bool
    @Binding var isPulling: Bool
    @Binding var pullDistance: CGFloat
    let action: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far a pull must travel before letting go refreshes the list.
    static let triggerDistance: CGFloat = 72

    /// How much of that distance the current pull has travelled, `0...1`, for the badge's ring.
    private var pullProgress: CGFloat {
        min(max(pullDistance / Self.triggerDistance, 0), 1)
    }

    /// True once the pull is long enough that letting go refreshes.
    private var isArmed: Bool {
        isPulling && pullDistance > Self.triggerDistance
    }

    func body(content: Content) -> some View {
        if SeekDevice.isPhone {
            content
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
                        // The knob fills with the pull, turns green when armed, then spins while loading.
                        SeekRefreshBadge(progress: isRefreshing ? 1 : pullProgress, isRefreshing: isRefreshing)
                            .padding(.top, 8)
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
