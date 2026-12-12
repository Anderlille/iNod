import NodeSeekClient
import NodeSeekCore
import SwiftUI

struct NotificationsView: View {
    var desktopTab: NotificationTab? = nil
    @Environment(AccountSession.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection = NotificationTab.messages
    @State private var isMarkingRead = false
    @State private var confirmsRead = false
    @State private var readError: String?

    private var title: String { desktopTab == .messages ? "私聊" : "通知" }

    var body: some View {
        Group {
            if let user = account.user {
                if let desktopTab {
                    desktopContent(tab: desktopTab, userID: user.id)
                } else {
                    // Give the list's refresh control room below the fixed header.
                    VStack(spacing: 0) {
                        header(userID: user.id)
                        InboxPages(userID: user.id, selection: $selection)
                    }
                    .id(user.id)
                }
            } else {
                MemberSignInView()
            }
        }
        .background(Color.seekCanvas.ignoresSafeArea())
        .navigationTitle(title)
        .toolbarVisibility(.hidden, for: .navigationBar)
        .alert("无法标为已读", isPresented: Binding(
            get: { readError != nil },
            set: { if !$0 { readError = nil } }
        )) {
            Button("好", role: .cancel) { readError = nil }
        } message: {
            Text(readError ?? "")
        }
    }

    private func desktopContent(tab: NotificationTab, userID: Int) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.title2.bold())
                .foregroundStyle(Color.seekInk)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, SeekLayout.gutter)
                .padding(.vertical, 12)
                .frame(maxWidth: SeekLayout.columnWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottom) { Color.seekHairline.frame(height: 0.5) }

            switch tab {
            case .activity: NoticesListView(userID: userID, isSelected: true)
            case .messages: MessageThreadsView(userID: userID, isSelected: true)
            }
        }
        .id(userID)
        .macToolbar(.trailing, items: hasUnread(tab) ? [
            MacToolbarItem(id: "mark-inbox-read", label: "全部标为已读",
                           image: tab == .messages ? .inkMarkMailRead : .inkReadAll, isEnabled: !isMarkingRead,
                           action: { requestMarkAllRead(tab, userID: userID) })
        ] : [])
        .alert("将所有私聊标为已读？", isPresented: $confirmsRead) {
            Button("取消", role: .cancel) { }
            Button("全部标为已读") { Task { await markAllRead(.messages, userID: userID) } }
        }
    }

    private func header(userID: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text("通知")
                    .font(.title2.bold())
                    .foregroundStyle(Color.seekInk)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if hasUnread(selection) {
                    markAllReadButton(userID: userID)
                }
            }
            .frame(minHeight: 44)

            HStack(spacing: 0) {
                glassTabs.frame(minWidth: 0, maxWidth: .infinity)
                if !typeSize.isAccessibilitySize {
                    Color.clear.frame(minWidth: 0, maxWidth: .infinity).frame(height: 0)
                }
            }
            .padding(.bottom, 8)
        }
        .padding(.top, 8)
        .padding(.horizontal, SeekLayout.gutter)
        .frame(maxWidth: SeekLayout.columnWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private var glassTabs: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 8) {
                ForEach(NotificationTab.allCases) { tab in
                    let isSelected = tab == selection
                    let isUnread = showsUnreadDot(tab)
                    let glass = isSelected ? Glass.regular.tint(Color.seekGreen.opacity(0.18)) : Glass.regular
                    Button {
                        withAnimation(NotificationTab.animation(reduceMotion: reduceMotion)) { selection = tab }
                    } label: {
                        HStack(spacing: 5) {
                            Text(tab.rawValue)
                                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                .foregroundStyle(isSelected ? Color.seekInk : .secondary)
                            if isUnread {
                                Circle()
                                    .fill(Color.seekGreen)
                                    .frame(width: 5, height: 5)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.vertical, 6)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 44)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(glass.interactive(), in: .capsule)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityValue(isUnread ? Text("有未读") : Text(""))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("通知类型")
    }

    private func requestMarkAllRead(_ tab: NotificationTab, userID: Int) {
        if tab == .messages { confirmsRead = true }
        else { Task { await markAllRead(tab, userID: userID) } }
    }

    private func markAllReadButton(userID: Int) -> some View {
        Button {
            requestMarkAllRead(selection, userID: userID)
        } label: {
            Image(selection == .messages ? .inkMarkMailRead : .inkReadAll)
                .font(.headline)
                .frame(width: 44, height: 44)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.seekButtonIcon)
        .accessibilityLabel("全部标为已读")
        .disabled(isMarkingRead)
        .confirmationDialog("将所有私聊标为已读？", isPresented: $confirmsRead, titleVisibility: .visible) {
            Button("全部标为已读") { Task { await markAllRead(.messages, userID: userID) } }
        }
    }

    // Counts can arrive before the rows. Keep mark-all actions tied to actual unread rows.
    private func showsUnreadDot(_ tab: NotificationTab) -> Bool {
        let count = tab == .messages ? account.inbox.unreadMessageCount : (account.inbox.unreadNoticeCount ?? 0)
        return count > 0 || hasUnread(tab)
    }

    private func hasUnread(_ tab: NotificationTab) -> Bool {
        switch tab {
        case .activity:
            account.inbox.notices.values.contains { $0.items.contains { !$0.viewed } }
        case .messages:
            account.inbox.threads?.items.contains { !$0.viewed } == true
        }
    }

    private func markAllRead(_ tab: NotificationTab, userID: Int) async {
        guard !isMarkingRead else { return }
        isMarkingRead = true
        defer { isMarkingRead = false }
        do {
            switch tab {
            case .messages: try await account.inbox.markAllMessagesRead(userID: userID)
            case .activity: try await account.inbox.markAllNoticesRead(userID: userID)
            }
        } catch is CancellationError { }
        catch { readError = SiteError.displayMessage(for: error) }
    }
}
