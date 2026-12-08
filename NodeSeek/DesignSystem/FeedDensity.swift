import SwiftUI

/// How large the feed and inbox cards read. Stored under `feed.density`.
///
/// The reader asked for slightly smaller cards, so `standard` keeps today's sizes and the other two
/// step down from there.
enum FeedDensity: String, CaseIterable, Identifiable {
    case standard, medium, compact

    var id: Self { self }
    var title: String { switch self { case .standard: "默认"; case .medium: "中等"; case .compact: "精巧" } }

    /// The gap between the card's edge and its content.
    var cardPadding: CGFloat { switch self { case .standard: 16; case .medium: 13; case .compact: 11 } }
    /// The gap between the card's rows.
    var contentSpacing: CGFloat { switch self { case .standard: 10; case .medium: 8; case .compact: 6 } }
    /// Points added to the scaled avatar size, so the avatar keeps shrinking with the text.
    var avatarBoost: CGFloat { switch self { case .standard: 4; case .medium: 2; case .compact: 0 } }
    var titleFont: Font {
        switch self {
        case .standard: .headline
        case .medium: .subheadline.weight(.semibold)
        case .compact: .footnote.weight(.semibold)
        }
    }
    var authorFont: Font {
        switch self {
        case .standard: .subheadline
        case .medium: .footnote
        case .compact: .caption
        }
    }
    /// The notification cards carry a larger avatar and their own padding.
    var inboxPadding: CGFloat { switch self { case .standard: 14; case .medium: 12; case .compact: 10 } }
    var inboxAvatarSize: CGFloat { switch self { case .standard: 40; case .medium: 36; case .compact: 32 } }
}

/// How many lines a feed card's title may take. Stored under `feed.titleLines`.
enum FeedTitleLines: Int, CaseIterable, Identifiable {
    case one = 1, two = 2, three = 3, all = 0

    var id: Int { rawValue }
    var title: String { self == .all ? "全部" : "\(rawValue) 行" }
    /// `nil` lets the title wrap freely.
    var limit: Int? { self == .all ? nil : rawValue }
}
