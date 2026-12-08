import SwiftUI

/// The iPhone's pull to refresh indicator: a small round knob that sits in the gap the pull opens above the
/// first card.
///
/// It carries a green twelve-spoke spinner. Pulling turns it in proportion to the pull, so the reader can see how
/// far they are; once the pull is long enough letting go refreshes, and while the new list loads it keeps turning.
struct SeekRefreshBadge: View {
    /// The knob's diameter, so callers can centre it in the gap the bounce opens.
    static let diameter: CGFloat = 22

    /// How much of the pull needed to refresh has been travelled, `0...1`.
    let progress: CGFloat
    let isRefreshing: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One turn takes this long, in seconds.
    private static let period: Double = 0.9
    /// A full pull turns the spinner this far, so it stops at an angle instead of back where it started.
    private static let pullTurn: Double = 300
    /// The spoke opacity ladder: the leading spoke is brightest and the tail fades out.
    private static let spokeStrength: [Double] = (0..<12).map { 0.18 + 0.82 * Double($0) / 11 }

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.seekCard)
            Circle()
                .strokeBorder(Color.seekHairline, lineWidth: 0.5)
            if isRefreshing, !reduceMotion {
                TimelineView(.animation) { timeline in
                    let seconds = timeline.date.timeIntervalSinceReferenceDate
                    spinner(turned: seconds.truncatingRemainder(dividingBy: Self.period) / Self.period * 360)
                }
            } else {
                // Pulling, armed, or refreshing with reduce motion: the spinner holds the angle the pull reached.
                spinner(turned: Double(min(max(progress, 0), 1)) * Self.pullTurn)
            }
        }
        .frame(width: Self.diameter, height: Self.diameter)
    }

    private func spinner(turned degrees: Double) -> some View {
        ZStack {
            ForEach(0..<12, id: \.self) { index in
                Capsule()
                    .foregroundStyle(Color.seekGreen.opacity(Self.spokeStrength[index]))
                    .frame(width: 1.5, height: 4)
                    .offset(y: -5.2)
                    .rotationEffect(.degrees(Double(index) * 30))
            }
        }
        .rotationEffect(.degrees(degrees))
    }
}
