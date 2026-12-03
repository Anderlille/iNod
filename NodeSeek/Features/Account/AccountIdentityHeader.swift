import NodeSeekCore
import SwiftUI

struct AccountIdentityHeader: View {
    let user: SignedInUser
    var isContributor = false

    var body: some View {
        VStack(spacing: 12) {
            AvatarView(name: user.name, url: user.avatarURL, size: 80)
            Text(user.name).font(.title.bold()).foregroundStyle(Color.seekInk)
            if isContributor {
                // Side by side when the row has room; stacked on narrow widths and large text.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { memberNumber; ContributorLabel() }
                    VStack(spacing: 8) { memberNumber; ContributorLabel() }
                }
            } else {
                memberNumber
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityTitle)
    }

    private var memberNumber: some View {
        HStack(spacing: 8) {
            Text("UID \(user.id.formatted(.number.grouping(.never)))")
            if let level = user.level { Text("Lv \(level)") }
        }
        .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 14).padding(.vertical, 7)
        .background(Color.seekTray, in: .capsule)
    }

    private var accessibilityTitle: String {
        let credit = isContributor ? "，" + ContributorLabel.title : ""
        return "\(user.name)\(credit)，查看个人主页"
    }
}
