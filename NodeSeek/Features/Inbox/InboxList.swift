import NodeSeekClient
import NodeSeekCore
import SwiftUI

struct InboxList<Item: Identifiable, LeadingContent: View, Row: View>: View {
    let items: [Item]?
    let emptyTitle: String
    let emptySymbol: ImageResource
    let error: LoadFailure?
    let isBusy: Bool
    let reload: () async -> Void
    let isSelected: Bool
    let leadingContent: LeadingContent
    @ViewBuilder let row: (Item) -> Row
    @Environment(AccountSession.self) private var account
    @State private var isRefreshing = false
    @State private var showsVerification = false
    /// The iPhone's own pull to refresh, which keeps the list still while it loads.
    @State private var isPullRefreshing = false
    @State private var isPulling = false
    @State private var pullDistance: CGFloat = 0
    @State private var isAtTop = true

    var body: some View {
        Group {
            // An iPhone draws its own pull to refresh, so the system control must stay off it.
            if SeekDevice.isPhone {
                list
            } else {
                list.refreshable {
                    isRefreshing = true
                    defer { isRefreshing = false }
                    await reload()
                }
            }
        }
        .background {
            if isSelected {
                Color.clear.menuRefreshable { await reload() }
            }
        }
        .overlay {
            if items?.isEmpty != false, !isRefreshing {
                if let error {
                    LoadFailureView(failure: error, isRetrying: isBusy,
                                    offersWebsite: account.website.needsWebsite || account.signInStatus == .signedOut,
                                    retry: { Task { await reload() } }, verify: { showsVerification = true })
                } else if items == nil || isBusy {
                    // The same green spinner as the pull to refresh, so the inbox does not flash a grey one.
                    SeekRefreshBadge(progress: 1, isRefreshing: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("正在加载"))
                } else {
                    ContentUnavailableView(emptyTitle, image: emptySymbol)
                        .allowsHitTesting(false)
                }
            }
        }
        .sheet(isPresented: $showsVerification, onDismiss: { Task { await reload() } }) {
            WebsiteView(initialURL: NodeSeekRoute.home.url)
        }
    }

    /// The list itself, without the refresh control that differs by device.
    private var list: some View {
        List {
            leadingContent
            if let items, !items.isEmpty {
                if let error {
                    // Keep what's already listed and note the failure above it.
                    Section {
                        LoadFailureBanner(failure: error, isRetrying: isBusy) { Task { await reload() } }
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                ForEach(items, content: row)
                    // The list's readable margins already inset a row by one gutter, so an iPhone card
                    // keeps zero side insets and lines up with the feed's cards.
                    .listRowInsets(SeekDevice.isPhone
                                   ? EdgeInsets(top: PostRow.listVerticalInset, leading: 0,
                                                bottom: PostRow.listVerticalInset, trailing: 0)
                                   : EdgeInsets(top: 12, leading: 0, bottom: 12, trailing: 0))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(SeekDevice.isPhone ? .hidden : .automatic)
                    .listRowSeparatorTint(.seekHairline)
            } else {
                // Keep the list scrollable when neither a search field nor inbox rows are visible.
                Color.clear
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityHidden(true)
            }
        }
        .listStyle(.plain)
        .accessibilityHidden(!isSelected)
        .scrollContentBackground(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .readableContentMargins()
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y <= 1 } action: { _, atTop in
            isAtTop = atTop
        }
        .modifier(PhonePullToRefresh(isRefreshing: isPullRefreshing, isAtTop: isAtTop,
                                     isPulling: $isPulling, pullDistance: $pullDistance) {
            await refreshByPull()
        })
    }

    /// The iPhone's pull: the badge above the first card stays up until the new list has arrived.
    private func refreshByPull() async {
        isPullRefreshing = true
        defer { isPullRefreshing = false }
        await reload()
    }
}
