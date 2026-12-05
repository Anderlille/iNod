import NodeSeekCore
import NodeSeekClient
import SwiftUI

struct ConversationView: View {
    let peer: MessageRecipient
    let userID: Int
    @Environment(AccountSession.self) private var account
    @Environment(\.scenePhase) private var scenePhase
    @State private var loadID: UUID?
    private var outbox: ConversationOutbox? { account.inbox.outboxes[peer.id] }
    @State private var error: LoadFailure?
    private var conversation: ConversationData? { account.inbox.conversations[peer.id] }
    @State private var draft = MessageDraft()
    @State private var draftLoaded = false
    @State private var hasLoadedOnce = false
    @State private var isVisible = false
    @State private var isNearBottom = true
    @State private var hasNewMessages = false
    @State private var visibleIDs: Set<Int> = []
    @State private var sendCount = 0
    @State private var showsPreview = false
    @State private var showsStickers = false
    @FocusState private var isFocused: Bool

    private var messageText: String { draft.content.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let peerName = conversation?.peer.name ?? peer.name

        AccountDataView(value: conversation, error: error, isBusy: loadID != nil,
                        margins: .keepsGutter, in: .scrollView,
                        retry: { await refreshManually() }) { data in
            ScrollViewReader { proxy in
                ScrollView {
                    ConversationTimeline(messages: data.items, userID: userID, outbox: outbox,
                                         visibilityChanged: updateVisibility,
                                         retry: { row in
                                             account.inbox.retryMessage(row, peerID: peer.id, userID: userID)
                                         },
                                         quote: quote)
                }
                .defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(isNearBottom ? .bottom : .top, for: .sizeChanges)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
                .overlay {
                    if data.items.isEmpty, outbox?.messages.isEmpty != false {
                        ContentUnavailableView("暂无消息", image: .inkEmptyConversation)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.height + geometry.contentInsets.bottom
                        - geometry.contentOffset.y - geometry.containerSize.height <= 80
                } action: { _, near in
                    isNearBottom = near
                }
                .onChange(of: sendCount) {
                    proxy.scrollTo("conversation-bottom", anchor: .bottom)
                    hasNewMessages = false
                }
                .onChange(of: data.items.last?.id, initial: true) { oldID, newID in
                    guard newID != nil else { return }
                    if oldID == nil || isNearBottom || oldID.map(visibleIDs.contains) == true {
                        proxy.scrollTo("conversation-bottom", anchor: .bottom)
                        hasNewMessages = false
                    } else if data.items.last?.receiverID == userID { hasNewMessages = true }
                }
                .overlay(alignment: .bottom) {
                    if hasNewMessages, let last = data.items.last, !visibleIDs.contains(last.id) {
                        Button("新消息", image: .inkNewMessage) {
                            proxy.scrollTo("conversation-bottom", anchor: .bottom)
                            hasNewMessages = false
                        }.buttonStyle(.glass).padding(.bottom, 8)
                    }
                }
            }
        }
        .navigationTitle(peerName)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MessageComposer(text: $draft.content,
                canSend: outbox?.isSending == false && !messageText.isEmpty && conversation != nil && account.user?.id == userID,
                focus: $isFocused,
                onStickers: { isFocused = false; showsStickers = true },
                onPreview: { isFocused = false; showsPreview = true },
                onSend: send)
        }
        // The composer sits in the bottom inset, outside the page's own canvas. Without a backdrop
        // there, the glass has nothing to sample and the area under it shows the window's black
        // once the keyboard leaves.
        .background(SeekCanvas())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: MemberDestination.profile(peer.id)) {
                    AvatarView(name: peerName, url: peer.avatarURL, size: 38)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("查看 \(peerName) 的主页")
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .onAppear {
            if !draftLoaded { draft = MessageDraftStore.load(ownerID: userID, peerID: peer.id); draftLoaded = true }
            isVisible = true
        }
        .onDisappear { isVisible = false }
        .onChange(of: draft) { if draftLoaded { MessageDraftStore.save(draft, ownerID: userID, peerID: peer.id) } }
        .task {
            let shouldForce = hasLoadedOnce
            hasLoadedOnce = true
            await load(force: shouldForce, replacingCurrentLoad: true)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(error == nil ? 4 : 15)) } catch { return }
                guard !Task.isCancelled, scenePhase.isPollingActive else { continue }
                await load(force: true)
            }
        }
        .onChange(of: scenePhase) { previous, phase in
            if previous != .active, phase == .active, isVisible, hasLoadedOnce {
                Task { await load(force: true) }
            }
        }
        .onChange(of: account.inbox.unreadMessageCount) { previous, count in
            if count > previous, isVisible {
                Task { await load(force: true) }
            }
        }
        .task(id: visibleIDs) {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            await markVisibleRead()
        }
        .refreshable { await refreshManually() }
        .sheet(isPresented: $showsPreview) {
            ForumNavigationStack {
                ScrollView { ForumMarkdown(markdown: messageText).padding(20).frame(maxWidth: .infinity, alignment: .leading) }
                    .navigationTitle("私信预览").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { showsPreview = false } }

            }
        }
        .sheet(isPresented: $showsStickers) { StickerPickerView { sticker in draft.content += ":\(sticker.code):" } }
    }

    private func updateVisibility(_ id: Int, _ visible: Bool) {
        if visible {
            visibleIDs.insert(id)
            if id == conversation?.items.last?.id { hasNewMessages = false }
        } else {
            visibleIDs.remove(id)
        }
    }

    private func refreshManually() async {
        await load(force: true, replacingCurrentLoad: true)
    }

    private func load(force: Bool = false, replacingCurrentLoad: Bool = false) async {
        guard account.user?.id == userID, !Task.isCancelled, replacingCurrentLoad || loadID == nil else { return }
        let id = UUID()
        loadID = id
        defer { if loadID == id { loadID = nil } }
        error = nil
        let revision = account.revision
        do {
            try await account.inbox.loadConversation(peerID: peer.id, userID: userID, force: force)
        } catch is CancellationError {
            return
        } catch {
            if loadID == id, account.revision == revision, !Task.isCancelled { self.error = LoadFailure(error) }
            return
        }
        guard loadID == id else { return }
        loadID = nil
        await markVisibleRead()
    }

    private func markVisibleRead() async {
        guard !visibleIDs.isEmpty, !Task.isCancelled, isVisible, scenePhase == .active, account.user?.id == userID else { return }
        let revision = account.revision
        do {
            try await account.inbox.markConversationRead(visibleIDs: visibleIDs, peerID: peer.id, userID: userID)
        } catch is CancellationError {
        } catch {
            if loadID == nil, account.revision == revision, !Task.isCancelled { self.error = LoadFailure(error) }
        }
    }

    /// Drops the message into the composer as a Markdown quote, ready to answer.
    ///
    /// The site only accepts a new message, so quoting is the only way to point at an older one.
    private func quote(_ message: DirectMessage) {
        let quoted = message.content
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { "> \($0)" }
            .joined(separator: "\n")
        draft.content += draft.content.isEmpty ? "\(quoted)\n\n" : "\n\(quoted)\n\n"
        isFocused = true
    }

    private func send() {
        guard account.inbox.sendMessage(messageText, peerID: peer.id, userID: userID) != nil else { return }
        draft.content = ""
        MessageDraftStore.save(draft, ownerID: userID, peerID: peer.id)
        sendCount += 1
    }
}
