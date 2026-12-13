import SwiftUI
import UIKit

/// The iPhone's pull to refresh with a fixed indicator.
///
/// Pulling down at the top starts the refresh, but the list itself is frozen: no row follows the finger and no
/// empty band opens. The green spinner stays in one place, turning with the pull and spinning once the new
/// content is loading. The feed moves it below the pinned bar, at the top of the first post.
struct PhonePullToRefresh: ViewModifier {
    let isRefreshing: Bool
    let isAtTop: Bool
    let action: () async -> Void
    enum Placement {
        case top
        case belowPins(CGFloat?)
    }
    var placement: Placement = .top

    @GestureState private var dragActive = false
    @State private var drag = PullDrag()

    private struct PullDrag {
        var ignored = false
        var ownsPull = false
        var blocked = false
        var distance: CGFloat = 0

        mutating func update(_ translation: CGSize, atTop: Bool, refreshing: Bool) {
            // A scroll that reaches the top must stay a scroll until the next touch.
            guard !ignored else { return }
            blocked = blocked || refreshing
            // Reversing changes progress, never ownership. Only lift-off or cancellation
            // can hand the scroll view back to the next gesture.
            if ownsPull {
                distance = max(0, translation.height)
                return
            }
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
            ownsPull = true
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
                .scrollDisabled(drag.ownsPull && !drag.blocked && !isRefreshing)
                .sensoryFeedback(trigger: isArmed) { wasArmed, armed in
                    // One tap only, at the moment the pull becomes long enough to refresh.
                    armed && !wasArmed ? .impact(weight: .light, intensity: 0.7) : nil
                }
                .simultaneousGesture(
                    // Observe touch-down before the list can travel the first few points.
                    DragGesture(minimumDistance: 0, coordinateSpace: .global)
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
                        GeometryReader { overlay in
                            // The list and its overlay can start on different sides of the safe area.
                            // Convert the edge into the overlay's coordinates exactly once.
                            let origin = overlay.frame(in: .global).minY
                            let top: CGFloat? = switch placement {
                            case .top: 8
                            case .belowPins(let bottom): bottom.map { $0 - origin + 4 }
                            }
                            if let top, top >= 0 {
                                SeekRefreshBadge(progress: isRefreshing ? 1 : pullProgress, isRefreshing: isRefreshing)
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel("正在刷新")
                                    .accessibilityIdentifier("refresh-badge")
                                    .accessibilityHidden(!isRefreshing)
                                    .position(x: overlay.size.width / 2, y: top + SeekRefreshBadge.diameter / 2)
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
        } else {
            content
        }
    }
}

/// Observe the feed's vertical list from its first row. A gesture that starts upwards
/// is a normal scroll, even when it reverses and reaches the top without lifting.
struct FeedTopBoundary: UIViewRepresentable {
    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {}

    final class Probe: UIView {
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            observation = nil
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            guard let list = ancestor as? UIScrollView else { return }
            observation = list.observe(\.contentOffset, options: [.initial, .new]) { list, _ in
                MainActor.assumeIsolated {
                    guard list.isTracking || list.isDragging || list.isDecelerating else { return }
                    let top = -list.adjustedContentInset.top
                    if list.contentOffset.y < top { list.contentOffset.y = top }
                }
            }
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
