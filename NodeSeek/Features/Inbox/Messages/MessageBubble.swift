import NodeSeekCore
import SwiftUI

struct MessageBubble: View {
    let content: String
    let isMarkdown: Bool
    let identifier: String
    let own: Bool
    let label: Text?
    let joinsPrevious: Bool
    let joinsNext: Bool

    var body: some View {
        Group {
            if isMarkdown {
                ForumMarkdown(markdown: content, spacing: 8, expandsText: false, trailingLabel: caption)
            } else {
                let text = Text(ForumText.attributed(plainText, markdown: false))
                TextWithTrailingLabel(text: text, label: caption)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .foregroundStyle(Color.seekInk)
        .background {
            bubbleShape.fill(Color.seekCard)
                .overlay { if own { bubbleShape.fill(Color.seekGreen.opacity(0.13)) } }
                #if DEBUG
                // Selectable text widens the bubble's outer accessibility frame on Mac; expose the visual bubble bounds for layout tests.
                .overlay { Color.clear.accessibilityElement().accessibilityIdentifier(identifier) }
                #endif
        }
        .frame(maxWidth: 500, alignment: own ? .trailing : .leading)
        .frame(maxWidth: .infinity, alignment: own ? .trailing : .leading)
        .padding(own ? .leading : .trailing, 52)
    }

    private var plainText: String {
        guard let lastCharacter = content.lastIndex(where: { !$0.isNewline }) else { return "" }
        return String(content[...lastCharacter])
    }

    private var caption: Text? { label?.font(.caption).foregroundStyle(.secondary) }

    private var bubbleShape: UnevenRoundedRectangle {
        let top: CGFloat = joinsPrevious ? 5 : 16
        let bottom: CGFloat = joinsNext ? 5 : 16
        return .rect(topLeadingRadius: own ? 16 : top,
                     bottomLeadingRadius: own ? 16 : bottom,
                     bottomTrailingRadius: own ? bottom : 16,
                     topTrailingRadius: own ? top : 16)
    }
}
