import Foundation

/// A badge the site gives a member, such as 管理 or 侦探.
public struct ForumRole: Decodable, Sendable {
    public let name: String
    public let displayText: String?

    private enum CodingKeys: String, CodingKey { case name, displayText = "display_text" }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        displayText = try? container.decodeIfPresent(String.self, forKey: .displayText)
    }
}

public struct ForumUser: Decodable, Sendable {
    public let uid: Int
    public let name: String
    public let avatar: String?
    /// The badge the site puts beside the name, such as 楼主. Most members carry none.
    public let info: String?
    /// The badges the site gives the member, such as 管理 or 侦探.
    public let roles: [ForumRole]

    public var avatarURL: URL? { avatar.flatMap { URL(string: $0, relativeTo: NodeSeekRoute.origin)?.absoluteURL } ?? NodeSeekRoute.origin.appending(path: "avatar/\(uid).png") }

    private enum CodingKeys: String, CodingKey { case uid, name, avatar, info, roles }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = try container.decode(Int.self, forKey: .uid)
        name = try container.decode(String.self, forKey: .name)
        avatar = try container.decodeIfPresent(String.self, forKey: .avatar)
        // A member the site has not badged can send something other than a string here; that is no badge.
        info = try? container.decodeIfPresent(String.self, forKey: .info)
        roles = (try? container.decodeIfPresent([ForumRole].self, forKey: .roles)) ?? []
    }
}
