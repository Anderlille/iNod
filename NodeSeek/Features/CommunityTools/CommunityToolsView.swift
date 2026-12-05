import NodeSeekCore
import NodeSeekClient
import SwiftUI

struct CommunityToolsView: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.openAppDestination) private var openDestination
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showsSignIn = false
    @State private var showsMail = false

    /// NodeSeek's mailbox is its own service, reached with the same account.
    private static let mailURL = URL(string: "https://seek.li/")!

    var body: some View {
        List {
            Section {
                communityFeaturedTiles
                    .listRowInsets(CommunityMetrics.tilesRowInsets)
                    .listRowSeparator(.hidden)

                NavigationLink(value: AppDestination.memberSearch) {
                    SettingsRowContent(
                        title: "查找用户",
                        subtitle: "搜索用户名，或输入 UID 直达主页",
                        symbol: .inkFindMember
                    )
                }
                .accessibilityIdentifier("community-row-member-search")
                .communityRowStyle()

                NavigationLink(value: AppDestination.rulings(recordID: nil)) {
                    SettingsRowContent(
                        title: "管理记录",
                        subtitle: "查看版务处理公示与单条记录详情",
                        symbol: .inkRulings
                    )
                }
                .accessibilityIdentifier("community-row-rulings")
                .communityRowStyle()

                Button {
                    showsMail = true
                } label: {
                    SettingsRowContent(
                        title: "NodeSeek 邮箱",
                        subtitle: "用 NodeSeek 账号登录 seek.li，在应用内打开",
                        symbol: .inkWriteMail
                    )
                }
                .accessibilityIdentifier("community-row-mail")
                .communityRowStyle()

                invitationsEntry
                    .listRowInsets(CommunityMetrics.lastCommunityRowInsets)
            } header: {
                SeekSectionTitle(title: "社区")
            }
            .listRowBackground(Color.seekCard)
        }
        .seekGroupedList()
        .contentMargins(.top, 12, for: .scrollContent)
        .navigationTitle("社区工具")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showsSignIn) {
            SignInView()
        }
        .sheet(isPresented: $showsMail) {
            WebsiteView(initialURL: Self.mailURL)
        }
    }

    private var communityFeaturedTiles: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: CommunityMetrics.stackedTileSpacing))
            : AnyLayout(HStackLayout(spacing: CommunityMetrics.tileSpacing))

        return layout {
            Button {
                openDestination(.recommended)
            } label: {
                CommunityFeatureTile(
                    title: "推荐阅读",
                    subtitle: "社区精选与加精主题",
                    symbol: .inkFeatured,
                    tint: .seekGreen
                )
            }
            .buttonStyle(.seekCard)
            .hoverEffect(.highlight)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("community-tile-recommended")

            Button {
                openDestination(.luckyDraw)
            } label: {
                CommunityFeatureTile(
                    title: "抽奖工具",
                    subtitle: "公开随机数楼层开奖",
                    symbol: .inkDrawPrize,
                    tint: .orange
                )
            }
            .buttonStyle(.seekCard)
            .hoverEffect(.highlight)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("community-tile-lucky")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("community-featured-tiles")
    }

    @ViewBuilder
    private var invitationsEntry: some View {
        if let userID = account.user?.id {
            NavigationLink(value: AppDestination.invitations(userID: userID)) {
                SettingsRowContent(
                    title: "邀请朋友",
                    subtitle: "兑换与分享注册邀请码",
                    symbol: .inkInvite
                )
            }
            .accessibilityIdentifier("community-row-invitations")
        } else {
            Button {
                showsSignIn = true
            } label: {
                SettingsRowContent(
                    title: "邀请朋友",
                    subtitle: "登录后可兑换与管理注册邀请码",
                    symbol: .inkInvite,
                    badge: (text: "需登录", active: false)
                )
                .contentShape(.rect)
            }
            .buttonStyle(.seekRow)
            .accessibilityIdentifier("community-row-invitations")
        }
    }
}
