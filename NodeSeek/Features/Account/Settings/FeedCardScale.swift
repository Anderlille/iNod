import SwiftUI

/// How large the home feed's post cards and their text draw.
enum FeedCardScale: String, CaseIterable, Identifiable {
    case standard, medium, compact

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "默认"
        case .medium: "中等"
        case .compact: "精巧"
        }
    }

    /// The card's inner padding; the corner radius follows it so the curve keeps its proportion.
    var cardPadding: CGFloat {
        switch self {
        case .standard: 16
        case .medium: 13
        case .compact: 11
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .standard: PostRow.cornerRadius
        case .medium: 18
        case .compact: 15
        }
    }

    var stackSpacing: CGFloat {
        switch self {
        case .standard: 10
        case .medium: 8
        case .compact: 6
        }
    }

    var headerSpacing: CGFloat {
        switch self {
        case .standard: 8
        case .medium: 7
        case .compact: 6
        }
    }

    /// Multiplies the Dynamic Type-scaled avatar so it shrinks together with the card.
    var avatarFactor: CGFloat {
        switch self {
        case .standard: 1
        case .medium: 0.86
        case .compact: 0.73
        }
    }

    var titleFont: Font {
        switch self {
        case .standard: .headline
        case .medium: .subheadline.weight(.semibold)
        case .compact: .footnote.weight(.semibold)
        }
    }

    var authorFont: Font {
        switch self {
        case .standard: .subheadline.weight(.semibold)
        case .medium: .footnote.weight(.semibold)
        case .compact: .caption.weight(.semibold)
        }
    }

    var metadataFont: Font {
        switch self {
        case .standard: .caption
        case .medium: .caption
        case .compact: .caption2
        }
    }

    /// The notice and private-chat rows follow the same choice, so both lists read at one size.
    var inboxTitleFont: Font {
        switch self {
        case .standard: .headline
        case .medium: .subheadline
        case .compact: .footnote
        }
    }

    var inboxDetailFont: Font {
        switch self {
        case .standard: .subheadline
        case .medium: .footnote
        case .compact: .caption
        }
    }

    var inboxTimeFont: Font {
        switch self {
        case .standard: .caption
        case .medium: .caption
        case .compact: .caption2
        }
    }
}
