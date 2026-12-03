import Foundation
import NodeSeekCore
import Testing

struct ContributorListTests {
    @Test func matchesNamesIgnoringCaseAndSurroundingSpace() throws {
        let list = try ContributorList.decode(Data("""
        {"contributors": [{"name": "林风"}, {"name": "CloudWalker"}]}
        """.utf8))

        #expect(list.contains(name: "林风"))
        #expect(list.contains(name: " cloudwalker "))
        #expect(!list.contains(name: "阿泽"))
        #expect(!list.contains(name: ""))
    }

    @Test func skipsMalformedEntriesOnly() throws {
        let list = try ContributorList.decode(Data("""
        {"contributors": [{"name": 9900101}, {"name": "  "}, {"uid": 9900102}, {"name": "阿泽"}]}
        """.utf8))

        #expect(list.contributors == [Contributor(name: "阿泽")])
    }

    /// The file shipped in the app and read from the repository must stay readable,
    /// with every entry understood and nobody listed twice.
    @Test func shippedFileIsValid() throws {
        let file = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "NodeSeek/Features/Account/Contributors/contributors.json")
        let data = try Data(contentsOf: file)
        let list = try ContributorList.decode(data)

        let raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try #require(raw["contributors"] as? [Any])
        #expect(list.contributors.count == entries.count)
        let names = list.contributors.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        #expect(Set(names).count == names.count)
    }
}
