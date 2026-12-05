import NodeSeekClient
import NodeSeekCore
import SwiftUI

/// The feed and the comments both leave out a member's level, so it is read from their profile once and kept.
/// Every member costs one profile request, which the website's own cache then answers for the rest of the session.
@MainActor @Observable
final class MemberLevelStore {
    static let shared = MemberLevelStore()

    private var levels: [Int: Int] = [:]
    private var requests: [Int: Task<Void, Never>] = [:]
    private var failed: Set<Int> = []

    func level(for uid: Int) -> Int? { levels[uid] }

    func load(uid: Int, website: SiteDataStore) {
        guard levels[uid] == nil, requests[uid] == nil, !failed.contains(uid) else { return }
        requests[uid] = Task { [weak self] in
            do {
                let profile: AccountProfile = try await website.publicResource(.profile(uid))
                guard let level = profile.level else { return }
                self?.levels[uid] = level
            } catch {
                self?.failed.insert(uid)
            }
            self?.requests[uid] = nil
        }
    }
}

/// A member's level, and the badges the site itself puts beside their name.
struct MemberBadges: View {
    let uid: Int?
    /// The site's own badge. The post's author already shows 楼主, so that one is not repeated.
    var title: String? = nil
    var roles: [ForumRole] = []
    @Environment(AccountSession.self) private var account
    private let store = MemberLevelStore.shared

    var body: some View {
        HStack(spacing: 4) {
            if let title, !title.isEmpty, title != "楼主" {
                CommentBadge(title: title, tint: .seekGreen)
            }
            ForEach(roles, id: \.name) { role in
                if let text = role.displayText, !text.isEmpty {
                    CommentBadge(title: text, tint: .seekGreen)
                }
            }
            if let uid, let level = store.level(for: uid) {
                CommentBadge(title: "Lv \(level)", tint: .secondary)
            }
        }
        .task(id: uid) {
            guard let uid else { return }
            store.load(uid: uid, website: account.website)
        }
    }
}
