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
                        SeekRefreshBadge()
                            // The disc sits half over the bar above, the way the reader's reference does.
                            .offset(y: -6)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isRefreshing)
        } else {
            content
        }
    }
}

/// The refresh badge above the first card: a small dark disc holding the green spinner.
struct SeekRefreshBadge: View {
    var body: some View {
        SeekSpinner(diameter: 12)
            .frame(width: 32, height: 32)
            // A black-tinted glass disc reads the same over a dark and a light page.
            .glassEffect(.clear.tint(.black), in: .circle)
            .transition(.opacity)
    }
}

/// The classic twelve-spoke spinner, drawn in the app's green.
struct SeekSpinner: View {
    /// The width of the whole spinner, spokes included.
    var diameter: CGFloat = 22
    private static let spokes = 12
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { timeline in
            let phase = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
            ZStack {
                ForEach(0..<Self.spokes, id: \.self) { index in
                    Capsule()
                        .foregroundStyle(Color.seekGreen)
                        .frame(width: 2.5, height: 6)
                        .offset(y: -7)
                        .rotationEffect(.degrees(Double(index) / Double(Self.spokes) * 360))
                        .opacity(opacity(for: index, phase: phase))
                }
            }
            // Drawn at 22 points, then scaled, so the spokes keep their proportions at any size.
            .scaleEffect(diameter / 22)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    /// Each spoke fades along the circle, so the brightest one chases the rest.
    private func opacity(for index: Int, phase: Double) -> Double {
        let position = Double(index) / Double(Self.spokes) - phase
        let normalized = position - position.rounded(.down)
        return 0.15 + 0.85 * normalized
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
