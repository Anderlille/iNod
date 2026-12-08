import NodeSeekClient
import NodeSeekCore
import SwiftUI

/// Levels already resolved in this session, kept outside the rows.
///
/// SwiftUI throws away comment views when they scroll off screen. If the level lived only in a row's `@State`,
/// scrolling back would start from nil and the badge would disappear until the request finished again.
@MainActor
private enum MemberLevelCache {
    private static var levels: [Int: Int] = [:]

    static func cached(_ userID: Int) -> Int? { levels[userID] }

    static func remember(_ userID: Int, level: Int?) {
        guard let level else { return }
        levels[userID] = level
    }
}

/// A member's level beside their name, worked out the way the site does from their coins.
///
/// The thread page does not carry commenters' levels, so this reads the public profile once. The site store caches
/// that response, and a badge only starts loading while its row is on screen.
struct MemberLevelBadge: View {
    let userID: Int?

    @Environment(AccountSession.self) private var account
    @State private var loadedID: Int?
    @State private var level: Int?

    /// Read through the cache until this row has finished loading its own user.
    private var shownLevel: Int? {
        if loadedID == userID { return level }
        return userID.flatMap { MemberLevelCache.cached($0) }
    }

    var body: some View {
        HStack(spacing: 0) {
            if let shownLevel {
                CommentBadge(title: "Lv \(shownLevel)", symbol: .inkLevelBadge, tint: .blue)
            } else {
                // Keep a real (if empty) view here: an empty Group can be folded away, taking the task with it.
                Color.clear.frame(width: 1, height: 1)
            }
        }
        .task(id: userID) {
            guard let userID else { return }
            // Do not clear the badge: a reused row must never blink back to empty.
            if let cached = MemberLevelCache.cached(userID) {
                loadedID = userID
                level = cached
                return
            }

            let fromProfile: Int?
            if let profile: AccountProfile = try? await account.website.publicResource(.profile(userID)) {
                fromProfile = profile.level
            } else {
                fromProfile = nil
            }

            var resolved = fromProfile
            if resolved == nil {
                // Some profiles omit the coin field; the member lookup returns it as `coin`.
                if let matches: MemberSearchResponse = try? await account.website.load(.memberSearch(String(userID))),
                   let found = matches.memberList.first(where: { $0.id == userID }) {
                    resolved = found.level
                }
            }
            guard !Task.isCancelled else { return }

            MemberLevelCache.remember(userID, level: resolved)
            loadedID = userID
            level = resolved
        }
    }
}
