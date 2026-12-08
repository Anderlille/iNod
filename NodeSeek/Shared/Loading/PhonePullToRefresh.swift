import SwiftUI

/// The iPhone's pull to refresh.
///
/// The system refresh control pushes the whole list down and leaves a tall empty band above it. Here the list
/// stays where it is: a pull at the top freezes the scroll, and a small spinner appears above the first card.
struct PhonePullToRefresh: ViewModifier {
    let isRefreshing: Bool
    let isAtTop: Bool
    @Binding var isPulling: Bool
    @Binding var pullDistance: CGFloat
    let action: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far a pull must travel before letting go refreshes the list.
    static let triggerDistance: CGFloat = 72

    func body(content: Content) -> some View {
        if SeekDevice.isPhone {
            content
                // Freezing the scroll keeps the cards still while the reader pulls.
                .scrollDisabled(isPulling)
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
                    if isRefreshing || (isPulling && pullDistance > Self.triggerDistance) {
                        // The system's own activity indicator, at its small size.
                        ProgressView()
                            .controlSize(.small)
                            .padding(.top, 8)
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
