import Foundation

public struct ForumUser: Decodable, Sendable {
    public let uid: Int
    public let name: String
    public let avatar: String?
    /// The badge the site puts beside the name, such as 楼主. Most members carry none.
    public let info: String?

    public var avatarURL: URL? { avatar.flatMap { URL(string: $0, relativeTo: NodeSeekRoute.origin)?.absoluteURL } ?? NodeSeekRoute.origin.appending(path: "avatar/\(uid).png") }

    private enum CodingKeys: String, CodingKey { case uid, name, avatar, info }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uid = try container.decode(Int.self, forKey: .uid)
        name = try container.decode(String.self, forKey: .name)
        avatar = try container.decodeIfPresent(String.self, forKey: .avatar)
        // A member the site has not badged can send something other than a string here; that is no badge.
        info = try? container.decodeIfPresent(String.self, forKey: .info)
    }
}
