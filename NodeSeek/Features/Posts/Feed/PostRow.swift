import NodeSeekCore
import SwiftUI

struct PostRow: View {
    let post: PostSummary
    var isSelected = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var avatarSize: CGFloat = 26
    @AppStorage("feedCardScale") private var cardScale = FeedCardScale.standard
    @AppStorage("feedTitleLines") private var titleLines = FeedTitleLines.three

    static let cornerRadius: CGFloat = 22
    static let listVerticalInset: CGFloat = 6

    var body: some View {
        let date = post.parsedActivityDate
        let shape = RoundedRectangle(cornerRadius: cardScale.cornerRadius, style: .continuous)
        HStack(alignment: .top, spacing: cardScale.headerSpacing) {
            AvatarView(name: post.author, url: post.avatarURL, size: min(avatarSize * cardScale.avatarFactor, 32))
            VStack(alignment: .leading, spacing: cardScale.stackSpacing) {
                title
                    .font(cardScale.titleFont).foregroundStyle(Color.seekInk)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                authorRow
                PostMetadata(post: post, placement: .card(date), cardFont: cardScale.metadataFont)
            }
        }
        .padding(cardScale.cardPadding)
        // In the pinned carousel every card takes the tallest card's height; centring keeps the
        // spare height split evenly above and below instead of opening a gap under a short title.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            shape.fill(Color.seekCard)
                .overlay {
                    if isSelected {
                        shape.fill(Color.seekGreen.opacity(0.06))
                    }
                }
        }
        .overlay {
            if isSelected {
                shape.strokeBorder(Color.seekGreen.opacity(0.3), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect(cornerRadius: cardScale.cornerRadius))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: cardScale.cornerRadius))
        .contentShape(.hoverEffect, .rect(cornerRadius: cardScale.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(date: date))
    }

    @ViewBuilder private var title: some View {
        if post.pinned {
            Text(post.title).lineLimit(2)
        } else {
            Text(post.title).lineLimit(typeSize.isAccessibilitySize ? nil : titleLines.rawValue)
        }
    }

    private var authorRow: some View {
        HStack(spacing: cardScale.headerSpacing) {
            Text(post.author).font(cardScale.authorFont).foregroundStyle(.secondary).lineLimit(1)
            // The feed leaves the author's level out; the thread's comments still show it.
            // Read the pin together with the author, not alone in the corner.
            if post.pinned {
                PostPinLabel()
            }
            Spacer(minLength: 0)
        }
    }

    private func accessibilityText(date: Date?) -> String {
        var parts: [String] = []
        if post.pinned { parts.append("置顶") }
        parts.append(post.title)
        if let rank = post.rank, rank > 0 { parts.append(PostRankLabel.title(for: rank)) }
        if !post.author.isEmpty { parts.append(post.author) }
        if !post.category.isEmpty { parts.append(post.category) }
        if let date { parts.append(date.formatted(.relative(presentation: .named))) }
        parts.append("\(post.replies) 条回复")
        if post.views > 0 { parts.append("\(post.views) 次浏览") }
        return parts.joined(separator: "，")
    }
}

extension View {
    /// List row chrome for a `PostRow` card floating on the canvas.
    func postCardRow() -> some View {
        listRowSeparator(.hidden)
            .listRowBackground(Color.clear.disablesListBounce())
            .listRowInsets(EdgeInsets(top: PostRow.listVerticalInset, leading: 16,
                                      bottom: PostRow.listVerticalInset, trailing: 16))
    }
}
