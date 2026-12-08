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
        HStack(spacing: 0) {
            if let level {
                CommentBadge(title: "Lv \(level)", symbol: .inkLevelBadge, tint: .blue)
            } else {
                // Keep a real (if empty) view here: an empty Group can be folded away, taking the task with it.
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .task(id: userID) {
            level = nil
            guard let userID else { return }

            let fromProfile: Int?
            if let profile: AccountProfile = try? await account.website.publicResource(.profile(userID)) {
                fromProfile = profile.level
            } else {
                fromProfile = nil
            }
            if let fromProfile {
                level = fromProfile
                return
            }

            // Some profiles omit the coin field; the member lookup returns it as `coin`.
            guard let matches: MemberSearchResponse = try? await account.website.load(.memberSearch(String(userID))),
                  let found = matches.memberList.first(where: { $0.id == userID }) else { return }
            guard !Task.isCancelled else { return }
            level = found.level
        }
    }
}
