import SwiftUI

/// The iPhone's handle for pinned posts: a full-width bar that keeps them folded away until tapped.
struct PinnedPostCapsule: View {
    let count: Int
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(.inkPinnedPost)
                    .imageScale(.small)
                    .foregroundStyle(Color.seekGreen)
                    .accessibilityHidden(true)
                Text("置顶 \(count) 条")
                    .font(.subheadline)
                    .foregroundStyle(Color.seekInk)
                Spacer(minLength: 0)
                PinnedChevron(isExpanded: isExpanded)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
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
