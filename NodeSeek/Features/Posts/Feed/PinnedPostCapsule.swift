import SwiftUI

/// The iPhone's handle for pinned posts: a full-width bar that keeps them folded away until tapped.
struct PinnedPostCapsule: View {
    let count: Int
    let isExpanded: Bool
    /// Which pinned post the opened carousel is showing, so the bar can carry the page dots.
    var currentIndex = 0
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(.inkPinnedPost)
                    .imageScale(.small)
                    .foregroundStyle(Color.seekGreen)
                    .accessibilityHidden(true)
                Text("置顶 \(count) 条")
                    // A step down from `.footnote`, so the label still fits the thinner bar.
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if isExpanded, count > 1 {
                    PinnedPageDots(count: count, currentIndex: currentIndex)
                }
                PinnedChevron(isExpanded: isExpanded)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 20)
            .frame(maxWidth: .infinity)
            // The bar reads as one card with the posts below it, in both appearances.
            .background(Color.seekCard, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.seekRow)
        .accessibilityLabel(Text(isExpanded ? "收起置顶帖" : "展开置顶帖"))
        .accessibilityValue(Text("\(count) 篇"))
    }
}

/// The carousel's page dots, drawn inside the bar rather than under the cards.
private struct PinnedPageDots: View {
    let count: Int
    let currentIndex: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == currentIndex ? Color.seekInk : Color.secondary.opacity(0.35))
                    .frame(width: index == currentIndex ? 16 : 5, height: 5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A small chevron drawn in place, so the bar needs no extra icon asset.
private struct PinnedChevron: View {
    let isExpanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Chevron()
            .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            .frame(width: 8, height: 5)
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: isExpanded)
            .accessibilityHidden(true)
    }
}

private struct Chevron: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
