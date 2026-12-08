import NodeSeekClient
import NodeSeekCore
import SwiftUI

/// A member's level beside their name, worked out the way the site does from their coins.
///
/// The thread page does not carry commenters' levels, so this reads the public profile once. The site store caches
/// that response, and a badge only starts loading while its row is on screen.
struct MemberLevelBadge: View {
    let userID: Int?

    @Environment(AccountSession.self) private var account
    @State private var level: Int?

    var body: some View {
        Group {
            if let level {
                CommentBadge(title: "Lv \(level)", symbol: .inkLevelBadge, tint: .blue)
            }
        }
        .task(id: userID) {
            level = nil
            guard let userID else { return }
            guard let profile: AccountProfile = try? await account.website.publicResource(.profile(userID)) else { return }
            guard !Task.isCancelled else { return }
            level = profile.level
        }
    }
}
