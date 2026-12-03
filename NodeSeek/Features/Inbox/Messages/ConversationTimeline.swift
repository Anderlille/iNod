import NodeSeekCore
import NodeSeekClient
import SwiftUI

struct ConversationTimeline: View {
    let messages: [DirectMessage]
    let userID: Int
    let outbox: ConversationOutbox?
    let visibilityChanged: (Int, Bool) -> Void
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
                        .onScrollVisibilityChange(threshold: 0.01) { visible in
                            visibilityChanged(message.id, visible)
                        }
                        .onDisappear { visibilityChanged(message.id, false) }
                        .padding(.top, joinsPrevious ? 2 : (index == 0 ? 0 : 6))
                }
                .id(message.id)
            }
        }
    }

    private func joins(_ message: DirectMessage, _ date: Date?, _ neighbor: DirectMessage?, _ neighborDate: Date?) -> Bool {
        guard message.senderID == neighbor?.senderID, let date, let neighborDate else { return false }
        return calendar.isDate(date, inSameDayAs: neighborDate) && abs(date.timeIntervalSince(neighborDate)) <= 300
    }

    private func dayStyle(for date: Date) -> Date.FormatStyle {
        calendar.isDate(date, equalTo: .now, toGranularity: .year) ? .dateTime.month().day() : .dateTime.year().month().day()
    }
}
