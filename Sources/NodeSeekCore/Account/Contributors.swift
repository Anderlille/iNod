import Foundation

/// People credited for work on iNod, read from `contributors.json` and matched by NodeSeek name.
public struct ContributorList: Decodable, Equatable, Sendable {
    public let contributors: [Contributor]

    public init(contributors: [Contributor]) {
        self.contributors = contributors
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // One mistyped entry leaves out that person only, not everyone else in the file.
        let entries = try container.decode([Lossy<Contributor>].self, forKey: .contributors)
        contributors = entries.compactMap(\.value)
    }

    public static func decode(_ data: Data) throws -> Self {
        try JSONDecoder().decode(Self.self, from: data)
    }

    /// NodeSeek names don't tell case apart, so neither does the list.
    public func contains(name: String) -> Bool {
        let key = Contributor.key(name)
        return !key.isEmpty && contributors.contains { Contributor.key($0.name) == key }
    }

    private enum CodingKeys: String, CodingKey { case contributors }
}

public struct Contributor: Decodable, Equatable, Sendable {
    public let name: String

    public init(name: String) {
        self.name = name
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let name = try container.decode(String.self, forKey: .name)
        guard !Self.key(name).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .name, in: container, debugDescription: "Names aren't blank.")
        }
        self.init(name: name)
    }

    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private enum CodingKeys: String, CodingKey { case name }
}

private struct Lossy<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}
