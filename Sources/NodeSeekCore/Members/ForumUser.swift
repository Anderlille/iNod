import Foundation

public struct ForumUser: Decodable, Sendable {
    public let uid: Int
    public let name: String
    public let avatar: String?
    /// The titles the site shows beside the name, such as 管理 or Dev.
    public let roles: [ForumRole]?

    public init(uid: Int, name: String, avatar: String?, roles: [ForumRole]? = nil) {
        self.uid = uid
        self.name = name
        self.avatar = avatar
        self.roles = roles
    }

    public var avatarURL: URL? { avatar.flatMap { URL(string: $0, relativeTo: NodeSeekRoute.origin)?.absoluteURL } ?? NodeSeekRoute.origin.appending(path: "avatar/\(uid).png") }

    /// The titles as the site words them, without the empty ones.
    public var roleTitles: [String] {
        (roles ?? []).compactMap { role in
            let title = role.displayText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return title.isEmpty ? nil : title
        }
    }
}

/// One title the site gives a member, from `roles` in the thread's own data.
public struct ForumRole: Decodable, Sendable, Equatable {
    public let name: String
    public let displayText: String?

    private enum CodingKeys: String, CodingKey {
        case name
        case displayText = "display_text"
    }
}
