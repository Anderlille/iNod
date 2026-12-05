import SwiftUI

/// A thin strip above the pinned posts that folds the carousel away without leaving the list.
struct PinnedCollapseStrip: View {
    let count: Int
    @Binding var isCollapsed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                isCollapsed.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Text(isCollapsed ? "置顶 \(count) 条" : "置顶")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 22)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color.seekTray, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pinned-collapse-strip")
        .accessibilityLabel(isCollapsed ? "展开置顶帖子" : "收起置顶帖子")
        .accessibilityHint("共 \(count) 条置顶")
    }
}
