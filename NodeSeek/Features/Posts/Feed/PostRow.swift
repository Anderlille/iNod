import NodeSeekCore
import SwiftUI

struct PostRow: View {
    let post: PostSummary
    var isSelected = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var avatarSize: CGFloat = 22
    @AppStorage("feed.density") private var density = FeedDensity.standard
    @AppStorage("feed.titleLines") private var titleLines = FeedTitleLines.three

    static let cornerRadius: CGFloat = 22
    static let listVerticalInset: CGFloat = 6

    /// An iPhone follows the reader's layout setting; iPad and Mac keep the wide layout's sizes.
    private var usesDensity: Bool { SeekDevice.isPhone }

    var body: some View {
        let date = post.parsedActivityDate
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: usesDensity ? density.contentSpacing : 10) {
            header
            if !SeekDevice.isPhone {
                title
                    .font(.headline).foregroundStyle(Color.seekInk)
                    .lineSpacing(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            PostMetadata(post: post, placement: .card(date))
        }
        .padding(usesDensity ? density.cardPadding : 16)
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
        .contentShape(.rect(cornerRadius: Self.cornerRadius))
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Self.cornerRadius))
        .contentShape(.hoverEffect, .rect(cornerRadius: Self.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(date: date))
    }

    @ViewBuilder private var title: some View {
        // An iPhone takes the reader's line limit; the wide layouts keep their own rule.
        let limit: Int? = SeekDevice.isPhone
            ? titleLines.limit
            : (post.pinned ? 2 : (typeSize.isAccessibilitySize ? nil : 3))
        Text(post.title).lineLimit(limit)
    }

    /// The title as it reads beside the avatar on an iPhone: ink, tight leading, wrapping to the card's width.
    private var phoneTitle: some View {
        title
            .font(density.titleFont).foregroundStyle(Color.seekInk)
            .lineSpacing(2)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        // The title beside the avatar can wrap to three lines, so the avatar stays pinned to the top.
        HStack(alignment: SeekDevice.isPhone ? .top : .center, spacing: 8) {
            // An iPhone gives the avatar a little more room, since the title now sits beside it.
            AvatarView(name: post.author, url: post.avatarURL,
                       size: SeekDevice.isPhone ? min(avatarSize + density.avatarBoost, 36) : min(avatarSize, 32))
            if SeekDevice.isPhone {
                VStack(alignment: .leading, spacing: 4) {
                    phoneTitle
                    authorLine
                }
            } else {
                Text(post.author).font(.subheadline.weight(.semibold)).foregroundStyle(Color.seekInk).lineLimit(1)
                // Read the pin together with the author, not alone in the corner.
                if post.pinned {
                    PostPinLabel()
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// The author under the title on an iPhone, in grey so the title keeps the weight.
    @ViewBuilder private var authorLine: some View {
        HStack(spacing: 8) {
            Text(post.author)
                .font(density.authorFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if post.pinned {
                PostPinLabel()
            }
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
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: PostRow.listVerticalInset, leading: 16,
                                      bottom: PostRow.listVerticalInset, trailing: 16))
    }
}
