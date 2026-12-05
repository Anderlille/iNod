import SwiftUI

/// A native-style spinner: twelve tapered bars fading around a bordered disc.
///
/// The bars are green so the indicator reads as the app's own. Their cluster spans about half the
/// disc, which leaves the ring of empty space the reference screenshot shows between bars and border.
struct PullRefreshRing: View {
    /// How far the pull has come: 0 before it starts, 1 once releasing would refresh.
    let progress: CGFloat
    let isRefreshing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spins = false

    private static let barCount = 12
    private static let barWidth: CGFloat = 1.7
    private static let barHeight: CGFloat = 3.4
    /// Distance from the centre to a bar's own centre, measured from the reference: bars run from
    /// 0.23 to 0.50 of the disc's radius.
    private static let barRadius: CGFloat = 4.6
    private static let spinnerSize: CGFloat = 13

    private var isVisible: Bool { isRefreshing || progress > 0 }

    var body: some View {
        ZStack {
            Circle().fill(Color.seekCard)
            Circle().strokeBorder(Color.seekHairline, lineWidth: 0.5)
            bars.rotationEffect(.degrees(angle))
        }
        .frame(width: PullRefreshMetrics.diameter, height: PullRefreshMetrics.diameter)
        .opacity(isVisible ? 1 : 0)
        .scaleEffect(isVisible ? 1 : 0.86)
        .animation(.easeOut(duration: 0.18), value: isVisible)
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

    private var bars: some View {
        ZStack {
            ForEach(0..<Self.barCount, id: \.self) { index in
                Capsule()
                    .fill(Color.seekGreen) // design-check: allow 缓冲圈是小型状态指示，绿棒是它的识别色
                    .frame(width: Self.barWidth, height: Self.barHeight)
                    .offset(y: -Self.barRadius)
                    .rotationEffect(.degrees(Double(index) * 360 / Double(Self.barCount)))
                    .opacity(1 - Double(index) * 0.077)
            }
        }
        .frame(width: Self.spinnerSize, height: Self.spinnerSize)
    }

    /// The whole ring turns with the finger while pulling, then keeps turning on its own.
    private var angle: Double {
        if isRefreshing { return reduceMotion ? 0 : (spins ? 360 : 0) }
        return Double(progress) * 360
    }
}
