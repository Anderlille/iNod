import SwiftUI

/// The iPhone's pull to refresh indicator: a small round knob that floats above the first card.
///
/// Pulling fills its ring in proportion to the pull, so the reader can see how much is left. Once the pull is
/// long enough the ring turns green and letting go refreshes; while the new list loads the ring keeps turning.
struct SeekRefreshBadge: View {
    /// How much of the pull needed to refresh has been travelled, `0...1`.
    let progress: CGFloat
    let isRefreshing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isArmed: Bool { isRefreshing || progress >= 1 }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.seekCard)
            Circle()
                .strokeBorder(Color.seekHairline, lineWidth: 0.5)
            if isRefreshing {
                SeekTurningRing(reduceMotion: reduceMotion)
            } else {
                Circle()
                    .trim(from: 0, to: min(max(progress, 0), 1))
                    .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .foregroundStyle(isArmed ? Color.seekGreen : Color.seekInk)
                    .rotationEffect(.degrees(-90))
                    .padding(6)
            }
        }
        .frame(width: 28, height: 28)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isArmed)
        .accessibilityHidden(true)
    }
}

/// The ring that turns while the list loads: a three-quarter arc, leaving a gap that reads as motion.
///
/// Driven by `TimelineView` rather than a repeating animation, so it cannot get stuck at zero when SwiftUI
/// rebuilds the badge mid-refresh.
private struct SeekTurningRing: View {
    let reduceMotion: Bool

    /// One turn takes this long, in seconds.
    private static let period: Double = 0.9

    var body: some View {
        if reduceMotion {
            arc(turned: 0)
        } else {
            TimelineView(.animation) { timeline in
                let seconds = timeline.date.timeIntervalSinceReferenceDate
                arc(turned: seconds.truncatingRemainder(dividingBy: Self.period) / Self.period * 360)
            }
        }
    }

    private func arc(turned degrees: Double) -> some View {
        Circle()
            .trim(from: 0, to: 0.72)
            .stroke(style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            .foregroundStyle(Color.seekGreen)
            .padding(6)
            .rotationEffect(.degrees(degrees))
    }
}
