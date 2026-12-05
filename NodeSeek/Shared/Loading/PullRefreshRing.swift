import SwiftUI

/// The ring that stands in for the system refresh control while the list itself stays put.
///
/// It draws as a thin arc that fills up with the pull, then spins while the refresh runs. The stroke
/// is blurred a fraction of a point so its edge fades into the canvas instead of cutting a hard line.
struct PullRefreshRing: View {
    /// How far the pull has come: 0 before it starts, 1 once releasing would refresh.
    let progress: CGFloat
    let isRefreshing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spins = false

    private static let lineWidth: CGFloat = 2.2
    /// A soft edge: enough blur to round the stroke off, not enough to read as a glow.
    private static let edgeBlur: CGFloat = 0.6

    private var isVisible: Bool { isRefreshing || progress > 0 }

    var body: some View {
        ZStack {
            Circle()
                .stroke(style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                .foregroundStyle(Color.seekHairline)
            Circle()
                .trim(from: 0, to: isRefreshing ? 0.3 : progress)
                .stroke(style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                .foregroundStyle(Color.seekGreen)
                .rotationEffect(.degrees(angle))
        }
        .frame(width: PullRefreshMetrics.diameter, height: PullRefreshMetrics.diameter)
        .blur(radius: Self.edgeBlur)
        .opacity(isVisible ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: isVisible)
        .onChange(of: isRefreshing) { _, refreshing in
            guard refreshing, !reduceMotion else {
                spins = false
                return
            }
            spins = false
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                spins = true
            }
        }
        .accessibilityHidden(true)
    }

    /// The arc starts at twelve o'clock. While refreshing it keeps turning from there.
    private var angle: Double {
        guard isRefreshing else { return -90 }
        return reduceMotion ? -90 : (spins ? 270 : -90)
    }
}
