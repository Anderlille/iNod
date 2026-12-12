import NodeSeekCore
import Observation
import Foundation

@MainActor
@Observable
public final class InboxService {
    private var unreadCounts = InboxUnreadCounts(all: 0)
    public var unreadCount: Int { unreadCounts.all }
    public var unreadMessageCount: Int { unreadCounts.messages }
    public var unreadNoticeCount: Int? { unreadCounts.notices }
    public private(set) var threads: AccountPage<MessageThread>?
    public private(set) var conversations: [Int: ConversationData] = [:]
    public private(set) var notices: [NoticeKind: AccountPage<ForumNotice>] = [:]
    public private(set) var outboxes: [Int: ConversationOutbox] = [:]
    private let outboxDefaults: UserDefaults?
    private let website: any InboxWebsite
    private var userID: Int?
    private var session = 0
    private var changes = 0
    private var threadsChanged = 0
    private var allConversationsChanged = 0
    private var conversationsChanged: [Int: Int] = [:]
    private var noticesChanged: [NoticeKind: Int] = [:]
    private var markingMessageIDs: [Int: Set<Int>] = [:]

    init(website: any InboxWebsite, outboxDefaults: UserDefaults? = nil) {
        self.website = website
        self.outboxDefaults = outboxDefaults
    }

    func reset(userID: Int?, unreadCount: Int) {
        changes += 1
        session = changes
        self.userID = userID
        unreadCounts = InboxUnreadCounts(all: unreadCount)
        threads = nil
        conversations.removeAll()
        notices.removeAll()
        conversationsChanged.removeAll()
        noticesChanged.removeAll()
        markingMessageIDs.removeAll()
        outboxes.removeAll()
    }

    @discardableResult
    public func refreshUnread() async -> Bool {
        guard let userID else { return false }
        let version = changes
        do {
            let counts = try await website.unreadCounts(userID: userID)
            // A concurrent mark-read supersedes these counts, but the network is healthy.
            guard version == changes, !Task.isCancelled else { return true }
            let previous = unreadCounts
            unreadCounts = counts
            if let notices = counts.notices {
                await refreshLoadedLists(userID: userID, messages: counts.messages > previous.messages,
                                         activity: notices > (previous.notices ?? 0))
            } else if counts.all > previous.all {
                // Without a breakdown either list could contain the new item.
                await refreshLoadedLists(userID: userID, messages: true, activity: true)
            }
            return true
        } catch { return false }
    }

    private func refreshLoadedLists(userID: Int, messages: Bool, activity: Bool) async {
        var tasks: [Task<Void, Never>] = []
        if messages, threads != nil {
            tasks.append(Task { try? await loadThreads(userID: userID, force: true) })
        }
        for kind in notices.keys where activity {
            tasks.append(Task { try? await loadNotices(kind, userID: userID, force: true) })
        }
        for task in tasks {
            await task.value
        }
    }

    public func loadThreads(userID: Int, force: Bool = false) async throws {
        try checkOwner(userID)
        try await read(since: { threadsChanged }) {
            try await website.messageThreads(userID: userID, force: force)
        } apply: {
            threads = $0
        }
    }

    public func loadConversation(peerID: Int, userID: Int, force: Bool = false) async throws {
        try checkOwner(userID)
        try await read(since: { max(allConversationsChanged, conversationsChanged[peerID] ?? 0) }) {
            try await website.conversation(peerID: peerID, userID: userID, force: force)
        } apply: {
            if conversations[peerID] != $0 { conversations[peerID] = $0 }
            let outbox = outboxes[peerID] ?? ConversationOutbox(userID: userID, peerID: peerID, defaults: outboxDefaults)
            if outboxes[peerID] == nil { outboxes[peerID] = outbox }
            outbox.reconcile($0, userID: userID)
        }
    }

    public func loadNotices(_ kind: NoticeKind, userID: Int, force: Bool = false) async throws {
        try checkOwner(userID)
        try await read(since: { noticesChanged[kind] ?? 0 }) {
            try await website.notices(kind, userID: userID, force: force)
        } apply: {
            notices[kind] = $0
        }
    }

    public func markConversationRead(visibleIDs: Set<Int>, peerID: Int, userID: Int) async throws {
        try checkOwner(userID)
        let unread = conversations[peerID]?.items.filter { visibleIDs.contains($0.id) && !$0.viewed && $0.receiverID == userID }
        let ids = Set((unread ?? []).map(\.id)).subtracting(markingMessageIDs[peerID] ?? [])
        guard !ids.isEmpty else { return }
        markingMessageIDs[peerID, default: []].formUnion(ids)
        let version = session
        defer { if session == version { markingMessageIDs[peerID]?.subtract(ids) } }
        try await website.markMessagesRead(ids: ids.sorted(), peerID: peerID, userID: userID)
        try confirmMessageChange(version, peerID: peerID)
        updateConversation(peerID: peerID, userID: userID, ids: ids)
        refreshUnreadInBackground(session: version)
    }

    public func markAllMessagesRead(userID: Int) async throws {
        try checkOwner(userID)
        let version = session
        let previousThreads = Set(threads?.items ?? [])
        let previousIDs = conversations.mapValues { Set($0.items.map(\.id)) }
        try await website.markMessagesRead(ids: nil, peerID: nil, userID: userID)
        try confirmMessageChange(version, peerID: nil)
        updateThreads { previousThreads.contains($0) }
        for (peerID, ids) in previousIDs { updateConversation(peerID: peerID, userID: userID, ids: ids) }
        await refreshUnread()
        try checkSession(version)
    }

    public func markNoticesRead(_ kind: NoticeKind, ids: [Int]?, userID: Int) async throws {
        let version = session
        try await markNotices(kind, ids: ids, userID: userID)
        refreshUnreadInBackground(session: version)
    }

    public func markAllNoticesRead(userID: Int) async throws {
        try checkOwner(userID)
        let version = session
        var didMark = false
        var failure: (any Error)?
        defer { if didMark { refreshUnreadInBackground(session: version) } }
        for kind in NoticeKind.allCases {
            try Task.checkCancellation()
            try checkSession(version)
            do {
                try await markNotices(kind, ids: nil, userID: userID)
                didMark = true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
    }

    private func markNotices(_ kind: NoticeKind, ids: [Int]?, userID: Int) async throws {
        try checkOwner(userID)
        let version = session
        let affected = Set(ids ?? notices[kind]?.items.map(\.id) ?? [])
        try await website.markNoticesRead(kind, ids: ids, userID: userID)
        try confirmChange(version)
        noticesChanged[kind] = changes
        if let page = notices[kind] {
            notices[kind] = AccountPage(items: page.items.map { notice in
                var notice = notice
                if affected.contains(notice.id) { notice.viewed = true }
                return notice
            }, hasNext: page.hasNext, cursor: page.cursor)
        }
    }

    private func refreshUnreadInBackground(session version: Int) {
        Task { [weak self] in
            guard let self, self.session == version else { return }
            await self.refreshUnread()
        }
    }

    @discardableResult
    public func sendMessage(_ content: String, peerID: Int, userID: Int) -> Task<Void, Never>? {
        guard self.userID == userID, userID != peerID, !content.isEmpty,
              let data = conversations[peerID], let outbox = outboxes[peerID], !outbox.isSending else { return nil }
        let row = outbox.append(content, afterID: data.items.last?.id ?? 0)
        return deliver(row, in: outbox, peerID: peerID, userID: userID, retry: false)
    }

    @discardableResult
    public func retryMessage(_ row: OutgoingMessage, peerID: Int, userID: Int) -> Task<Void, Never>? {
        guard self.userID == userID, let outbox = outboxes[peerID], !outbox.isSending,
              let current = outbox.messages.first(where: { $0.id == row.id }), case .failed = current.delivery else { return nil }
        outbox.setDelivery(.sending, for: row.id)
        return deliver(row, in: outbox, peerID: peerID, userID: userID, retry: true)
    }

    private func deliver(_ row: OutgoingMessage, in outbox: ConversationOutbox, peerID: Int, userID: Int, retry: Bool) -> Task<Void, Never> {
        let version = session
        return Task {
            do {
                try checkSession(version)
                if retry {
                    // A timeout may have hidden a successful send. Look for it before posting again.
                    try await loadConversation(peerID: peerID, userID: userID, force: true)
                    try checkSession(version)
                    guard outbox.messages.contains(where: { $0.id == row.id }) else { return }
                }
                try await send(row.content, markdown: true, peerID: peerID, userID: userID)
                outbox.setDelivery(.confirmed, for: row.id)
            } catch {
                if session == version { outbox.setDelivery(.failed(LoadFailure(error).message), for: row.id) }
                return
            }
            try? await loadConversation(peerID: peerID, userID: userID, force: true)
        }
    }

    private func send(_ content: String, markdown: Bool, peerID: Int, userID: Int) async throws {
        try checkOwner(userID)
        let version = session
        try await website.sendMessage(content, markdown: markdown, peerID: peerID, userID: userID)
        try confirmMessageChange(version, peerID: peerID)
        if threads != nil {
            Task { [weak self] in
                guard let self, self.session == version else { return }
                try? await self.loadThreads(userID: userID, force: true)
            }
        }
    }

    private func checkOwner(_ userID: Int) throws {
        guard self.userID == userID else { throw CancellationError() }
    }

    private func checkSession(_ version: Int) throws {
        guard session == version else { throw CancellationError() }
    }

    private func read<Value>(
        since lastChange: () -> Int,
        fetch: () async throws -> Value,
        apply: (Value) -> Void
    ) async throws {
        let started = changes
        do {
            let value = try await fetch()
            try checkRead(started, since: lastChange())
            apply(value)
        } catch is CancellationError {
            // A write can invalidate a request while the page is still waiting for it.
            try checkRead(started, since: session)
            let retry = changes
            let value = try await fetch()
            try checkRead(retry, since: lastChange())
            apply(value)
        }
    }

    private func checkRead(_ version: Int, since lastChange: Int) throws {
        try Task.checkCancellation()
        guard version >= max(session, lastChange) else { throw CancellationError() }
    }

    private func confirmChange(_ version: Int) throws {
        try checkSession(version)
        changes += 1
    }

    private func confirmMessageChange(_ version: Int, peerID: Int?) throws {
        try confirmChange(version)
        threadsChanged = changes
        if let peerID {
            conversationsChanged[peerID] = changes
        } else {
            allConversationsChanged = changes
            conversationsChanged.removeAll()
        }
    }

    private func updateConversation(peerID: Int, userID: Int, ids: Set<Int>) {
        guard var value = conversations[peerID] else { return }
        for index in value.items.indices where value.items[index].receiverID == userID && ids.contains(value.items[index].id) {
            value.items[index].viewed = true
        }
        conversations[peerID] = value
        if let latest = value.items.last, latest.receiverID == userID, latest.viewed {
            updateThreads { thread in
                guard thread.id == peerID else { return false }
                if let id = thread.latestMessageID { return id == latest.id }
                return thread.createdAt == latest.createdAt && thread.preview == latest.content
            }
        }
    }

    private func updateThreads(where matches: (MessageThread) -> Bool) {
        guard let page = threads else { return }
        threads = AccountPage(items: page.items.map { item in
            var item = item
            if matches(item) { item.viewed = true }
            return item
        }, hasNext: page.hasNext, cursor: page.cursor)
    }
}
