import NodeSeekCore
import NodeSeekClient
import SwiftUI
import UIKit

struct ConversationTimeline: View {
    let messages: [DirectMessage]
    let userID: Int
    let outbox: ConversationOutbox?
    let visibilityChanged: (Int, Bool) -> Void
    var onQuote: (String) -> Void = { _ in }
    let retry: (OutgoingMessage) -> Void
    @Environment(\.calendar) private var calendar

    var body: some View {
        VStack(spacing: 0) {
            history
            ForEach(outbox?.messages ?? []) { row in
                VStack(alignment: .trailing, spacing: 2) {
                    MessageBubble(content: row.content, isMarkdown: true, identifier: "outgoing-message",
                                  own: true, label: row.delivery == .sending ? Text("发送中") : Text(row.date, format: .dateTime.hour().minute()),
                                  joinsPrevious: false, joinsNext: false)
                        .contextMenu {
                            if SeekDevice.isPhone {
                                Button("复制", image: .inkCopyLink) { UIPasteboard.general.string = row.content }
                                Button("引用", image: .inkQuoteReply) { onQuote(row.content) }
                            }
                            if case .failed = row.delivery {
                                Button("移除这条消息", role: .destructive) { outbox?.discardFailure(row.id) }
                            }
                        }
                    if case .failed(let reason) = row.delivery {
                        HStack(spacing: 6) {
                            Text(reason).foregroundStyle(.secondary)
                            Button("重试") { retry(row) }
                                .buttonStyle(.glass)
                                .controlSize(.regular)
                                .frame(minHeight: 44)
                                .disabled(outbox?.isSending == true)
                        }
                        .font(.caption)
                    }
                }
                .padding(.top, 6)
            }
            Color.clear.frame(height: 1).id("conversation-bottom").accessibilityHidden(true)
        }
        .frame(maxWidth: SeekLayout.readableWidth)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, SeekLayout.gutter)
        .padding(.vertical, 8)
    }

    private var history: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                let date = ForumDate.parse(message.createdAt)
                let previous = messages.indices.contains(index - 1) ? messages[index - 1] : nil
                let next = messages.indices.contains(index + 1) ? messages[index + 1] : nil
                let previousDate = previous.flatMap { ForumDate.parse($0.createdAt) }
                let joinsPrevious = joins(message, date, previous, previousDate)
                let joinsNext = joins(message, date, next, next.flatMap { ForumDate.parse($0.createdAt) })

                VStack(spacing: 0) {
                    if let date, previousDate.map({ calendar.isDate($0, inSameDayAs: date) }) != true {
                        Text(date, format: dayStyle(for: date))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, index == 0 ? 0 : 16)
                            .padding(.bottom, 8)
                            .accessibilityAddTraits(.isHeader)
                    }
                    let time = date.map { Text($0, format: .dateTime.hour().minute()) } ?? Text(verbatim: message.createdAt)
                    MessageBubble(content: message.content, isMarkdown: message.isMarkdown, identifier: "message-\(message.id)",
                                  own: message.senderID == userID, label: message.createdAt.isEmpty ? nil : time,
                                  joinsPrevious: joinsPrevious, joinsNext: joinsNext)
                        .modifier(phoneMessageMenu(text: message.content))
                        .onScrollVisibilityChange(threshold: 0.01) { visible in
                            visibilityChanged(message.id, visible)
                        }
                        .onDisappear { visibilityChanged(message.id, false) }
                        .padding(.top, joinsPrevious ? 2 : (index == 0 ? 0 : 6))
                    if SeekDevice.isPhone, showsReadState(for: message, at: index) {
                        Text(message.viewed ? "已读" : "未读")
                            .font(.caption2)
                            .foregroundStyle(message.viewed ? Color.secondary : Color.seekGreen)
                            .frame(maxWidth: .infinity, alignment: message.senderID == userID ? .trailing : .leading)
                            .padding(.trailing, message.senderID == userID ? 52 : 0)
                            .padding(.leading, message.senderID == userID ? 0 : 52)
                            .padding(.top, 2)
                            .accessibilityLabel(Text(message.viewed ? "已读" : "未读"))
                    }
                }
                .id(message.id)
            }
        }
    }

    /// The read state belongs under the last message of a run, so a burst of messages shows it once.
    private func showsReadState(for message: DirectMessage, at index: Int) -> Bool {
        guard message.senderID == userID else { return !message.viewed }
        let next = messages.indices.contains(index + 1) ? messages[index + 1] : nil
        return next?.senderID != userID
    }

    /// The iPhone's message actions: copy the text, or quote it into the composer.
    private func phoneMessageMenu(text: String) -> some ViewModifier {
        PhoneMessageMenu(text: text, onQuote: onQuote)
    }

    private func joins(_ message: DirectMessage, _ date: Date?, _ neighbor: DirectMessage?, _ neighborDate: Date?) -> Bool {
        guard message.senderID == neighbor?.senderID, let date, let neighborDate else { return false }
        return calendar.isDate(date, inSameDayAs: neighborDate) && abs(date.timeIntervalSince(neighborDate)) <= 300
    }

    private func dayStyle(for date: Date) -> Date.FormatStyle {
        calendar.isDate(date, equalTo: .now, toGranularity: .year) ? .dateTime.month().day() : .dateTime.year().month().day()
    }
}

/// Long-press actions for a message bubble. Only an iPhone offers them, so iPad and Mac keep the plain bubble.
private struct PhoneMessageMenu: ViewModifier {
    let text: String
    let onQuote: (String) -> Void

    func body(content: Content) -> some View {
        if SeekDevice.isPhone {
            content.contextMenu {
                Button("复制", image: .inkCopyLink) { UIPasteboard.general.string = text }
                Button("引用", image: .inkQuoteReply) { onQuote(text) }
            }
        } else {
            content
        }
    }
}
