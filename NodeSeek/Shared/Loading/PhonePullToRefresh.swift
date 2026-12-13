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
    var allowsPullAfterScroll = false

    @GestureState private var dragActive = false
    @State private var drag = PullDrag()

    private struct PullDrag {
        var ignored = false
        var ownsPull = false
        var blocked = false
        var distance: CGFloat = 0
        var origin: CGSize? = .zero
        var checkedDirection = false

        mutating func update(_ translation: CGSize, atTop: Bool, refreshing: Bool, allowsPullAfterScroll: Bool) {
            guard !ignored else { return }
            blocked = blocked || refreshing
            if !checkedDirection, max(abs(translation.width), abs(translation.height)) >= 8 {
                checkedDirection = true
                if abs(translation.width) >= abs(translation.height) {
                    ignored = true
                    return
                }
            }
            if !ownsPull && !atTop {
                // Do not count any of the distance used to scroll back to the top.
                ignored = !allowsPullAfterScroll
                origin = nil
                return
            }
            guard let origin else {
                self.origin = translation
                return
            }
            let dy = translation.height - origin.height
            let dx = translation.width - origin.width
            if ownsPull {
                distance = max(0, dy)
                return
            }
            guard max(abs(dx), abs(dy)) >= 8 else { return }
            if dy < 0 && allowsPullAfterScroll {
                self.origin = nil
                return
            }
            guard dy > abs(dx) else { ignored = true; return }
            ownsPull = true
            distance = dy
        }

        func qualifiesForRelease(_ translation: CGSize, threshold: CGFloat) -> Bool {
            guard ownsPull, let origin else { return false }
            let dy = translation.height - origin.height
            return dy > threshold && dy > abs(translation.width - origin.width)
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
                            drag.update(value.translation, atTop: isAtTop, refreshing: isRefreshing,
                                        allowsPullAfterScroll: allowsPullAfterScroll)
                        }
                        .onEnded { value in
                            defer { drag = PullDrag() }
                            guard isArmed, drag.qualifiesForRelease(value.translation, threshold: Self.triggerDistance) else { return }
                            Task { await action() }
                        }
                )
                .onChange(of: dragActive) { _, active in
                    if allowsPullAfterScroll {
                        ThreadReturnTrace.recordIfSampling("feed drag=\(active) pull=\(drag.ownsPull)")
                    }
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

/// Clamp overscroll while the feed hands a continuous drag over to pull-to-refresh.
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
            ThreadReturnTrace.trackFeed(list)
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
