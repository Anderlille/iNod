import Foundation
import NodeSeekCore
import Observation

/// Who gets the iNod contributor label. The list ships in the app as `contributors.json`;
/// once per launch the same file is read from the repository's main branch, so a newly credited
/// person shows up without waiting for a release. When that read fails the shipped list stays.
@MainActor @Observable
final class ContributorDirectory {
    static let shared = ContributorDirectory()

    private static let latest = URL(string: "https://raw.githubusercontent.com/chentyke/iNod/main/NodeSeek/Features/Account/Contributors/contributors.json")!

    private(set) var list: ContributorList
    @ObservationIgnored private var checked = false

    init(bundle: Bundle = .main) {
        list = bundle.url(forResource: "contributors", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? ContributorList.decode($0) }
            ?? ContributorList(contributors: [])
    }

    func contains(name: String) -> Bool {
        list.contains(name: name)
    }

    /// Reads the repository's list once per launch, or again when `force` is set (pull to refresh).
    func refresh(force: Bool = false) async {
        guard force || !checked else { return }
        checked = true
        var request = URLRequest(url: Self.latest, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let latest = try? ContributorList.decode(data) else { return }
        list = latest
    }
}
