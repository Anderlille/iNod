import SwiftUI

/// The iPhone's pull to refresh with a fixed indicator.
///
/// Pulling down at the top starts the refresh, but the list itself is frozen: no row follows the finger and no
/// empty band opens. The green spinner stays in one place, turning with the pull and spinning once the new
/// content is loading. The feed centres it on the pinned bar instead of the list's top edge.
struct PhonePullToRefresh: ViewModifier {
    let isRefreshing: Bool
    let isAtTop: Bool
    @Binding var isPulling: Bool
    @Binding var pullDistance: CGFloat
    let action: () async -> Void
    /// Distance from the top of the list to the indicator; the feed moves it below the pinned bar.
    var indicatorOffset: CGFloat = 8

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far a pull must travel before letting go refreshes the list.
    static let triggerDistance: CGFloat = 72

    /// How much of that distance the current pull has travelled, `0...1`, for the spinner angle.
    private var pullProgress: CGFloat {
        min(max(pullDistance / Self.triggerDistance, 0), 1)
    }

    private var isArmed: Bool {
        isPulling && pullDistance > Self.triggerDistance
    }

    func body(content: Content) -> some View {
        if SeekDevice.isPhone {
            content
                // Freeze the list while the gesture owns the pull, and keep it frozen through the refresh:
                // a second pull during loading must not drag the rows down either.
                .scrollDisabled(isPulling || isRefreshing)
                .sensoryFeedback(trigger: isArmed) { wasArmed, armed in
                    // One tap only, at the moment the pull becomes long enough to refresh.
                    armed && !wasArmed ? .impact(weight: .light, intensity: 0.85) : nil
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 8)
                        .onChanged { value in
                            guard isAtTop, value.translation.height > 0, !isRefreshing else {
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
                    // The knob is pinned here; only its angle and opacity change during the pull.
                    if isRefreshing || (isPulling && pullDistance > 16) {
                        SeekRefreshBadge(progress: isRefreshing ? 1 : pullProgress, isRefreshing: isRefreshing)
                            .padding(.top, indicatorOffset)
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

/// Keeps the system refresh control only where the custom indicator does not replace it.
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
