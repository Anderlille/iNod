import SwiftUI

/// A small green capsule beside the member number for people credited in `contributors.json`.
struct ContributorLabel: View {
    static let title = "Nosbook 贡献者"

    var body: some View {
        Text(Self.title)
            .font(.footnote.weight(.semibold)).foregroundStyle(Color.seekGreen)
            .lineLimit(1)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Color.seekGreen.opacity(0.12), in: .capsule)
    }
}
