import Foundation
import NodeSeekCore
import Observation

public struct OutgoingMessage: Identifiable, Codable, Equatable {
    public enum Delivery: Codable, Equatable {
        case sending, confirmed, failed(String)
    }

    public let id: UUID
    public let content: String
    public let date: Date
    public fileprivate(set) var delivery: Delivery
    fileprivate var afterID: Int
}

/// Keeps a submitted message on screen until the website includes it in the conversation.
@MainActor @Observable
public final class ConversationOutbox {
    public private(set) var messages: [OutgoingMessage] {
        didSet {
            if messages.isEmpty { defaults?.removeObject(forKey: key) }
            else if let data = try? JSONEncoder().encode(messages) { defaults?.set(data, forKey: key) }
        }
    }
    public var isSending: Bool { messages.contains { $0.delivery == .sending } }
    private let defaults: UserDefaults?
    private let key: String

    init(userID: Int, peerID: Int, defaults: UserDefaults?) {
        key = "outgoing-messages-\(userID)-\(peerID)"
        self.defaults = defaults
        let saved = defaults?.data(forKey: key).flatMap { try? JSONDecoder().decode([OutgoingMessage].self, from: $0) }
        messages = (saved ?? []).map {
            var row = $0
            if row.delivery == .sending { row.delivery = .failed("上次发送未确认") }
            return row
        }
    }

    func append(_ content: String, afterID: Int) -> OutgoingMessage {
        let row = OutgoingMessage(id: UUID(), content: content, date: .now, delivery: .sending, afterID: afterID)
        messages.append(row)
        return row
    }

    func setDelivery(_ delivery: OutgoingMessage.Delivery, for id: UUID) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[index].delivery = delivery
    }

    public func discardFailure(_ id: UUID) {
        messages.removeAll { row in
            guard case .failed = row.delivery else { return false }
            return row.id == id
        }
    }

    func reconcile(_ conversation: ConversationData, userID: Int) {
        guard let oldest = messages.map(\.afterID).min() else { return }
        var remaining = messages
        for message in conversation.items.reversed().prefix(while: { $0.id > oldest }).reversed() where message.senderID == userID {
            let matches = remaining.indices.filter { remaining[$0].afterID < message.id && remaining[$0].content == message.content }
            guard let index = matches.first(where: {
                if case .failed = remaining[$0].delivery { return false }
                return true
            }) ?? matches.first else { continue }
            // Later reads include this same server ID. It can confirm only one copy of identical text.
            for other in matches { remaining[other].afterID = message.id }
            remaining.remove(at: index)
        }
        if remaining != messages { messages = remaining }
    }
}
