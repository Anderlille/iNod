import SwiftUI

/// The iPhone's pull to refresh with a fixed indicator.
///
/// Pulling down at the top starts the refresh, but the list itself is frozen: no row follows the finger and no
/// empty band opens. The green spinner stays in one place, turning with the pull and spinning once the new
/// content is loading. The feed moves it below the pinned bar, at the top of the first post.
struct PhonePullToRefresh: ViewModifier {
    let isRefreshing: Bool
    let isAtTop: Bool
    let action: () async -> Void
    /// Distance from the top of the list to the indicator; the feed moves it below the pinned bar.
    var indicatorOffset: CGFloat = 8
    var compactIndicator = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragActive = false
    @State private var drag = PullDrag()

    private struct PullDrag {
        var ignored = false
        var blocked = false
        var distance: CGFloat = 0

        mutating func update(_ translation: CGSize, atTop: Bool, refreshing: Bool) {
            // A scroll that reaches the top must stay a scroll until the next touch.
            guard !ignored else { return }
            blocked = blocked || refreshing
            if !atTop {
                ignored = true
                distance = 0
                return
            }
            if distance == 0 && max(abs(translation.width), abs(translation.height)) < 8 { return }
            guard translation.height > abs(translation.width) else {
                ignored = true
                distance = 0
                return
            }
            distance = translation.height
        }
    }

    /// How far a pull must travel before letting go refreshes the list.
    static let triggerDistance: CGFloat = 72

    /// How much of that distance the current pull has travelled, `0...1`, for the spinner angle.
    private var pullProgress: CGFloat {
        min(drag.distance / Self.triggerDistance, 1)
    }

    private var isArmed: Bool {
        isAtTop && !drag.blocked && !isRefreshing && drag.distance > Self.triggerDistance
    }

    func body(content: Content) -> some View {
        if SeekDevice.isPhone {
            content
                // Freeze the list while the gesture owns the pull, so no row is dragged down.
                .scrollDisabled(isAtTop && drag.distance > 0)
                .sensoryFeedback(trigger: isArmed) { wasArmed, armed in
                    // One tap only, at the moment the pull becomes long enough to refresh.
                    armed && !wasArmed ? .impact(weight: .light, intensity: 0.7) : nil
                }
                .simultaneousGesture(
                    // Observe touch-down before the list can travel the first few points.
                    DragGesture(minimumDistance: 0)
                        .updating($dragActive) { _, active, _ in active = true }
                        .onChanged { value in
                            drag.update(value.translation, atTop: isAtTop, refreshing: isRefreshing)
                        }
                        .onEnded { value in
                            defer { drag = PullDrag() }
                            guard isArmed, value.translation.height > Self.triggerDistance,
                                  value.translation.height > abs(value.translation.width) else { return }
                            Task { await action() }
                        }
                )
                .onChange(of: dragActive) { _, active in
                    // System cancellation resets GestureState without calling onEnded.
                    if !active { drag = PullDrag() }
                }
                .overlay(alignment: .top) {
                    // The knob is pinned here; only its angle and opacity change during the pull.
                    if isAtTop && (isRefreshing || (!drag.blocked && drag.distance > 16)) {
                        SeekRefreshBadge(progress: isRefreshing ? 1 : pullProgress, isRefreshing: isRefreshing)
                            // Fit the 12 pt gap and the first card's padding, even in compact mode.
                            .scaleEffect(compactIndicator ? 18 / SeekRefreshBadge.diameter : 1, anchor: .top)
                            .padding(.top, indicatorOffset)
                            .allowsHitTesting(false)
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
