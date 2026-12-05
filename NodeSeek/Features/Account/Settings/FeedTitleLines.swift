import SwiftUI

/// How many lines a home feed post title may take before it is cut off.
enum FeedTitleLines: Int, CaseIterable, Identifiable {
    case one = 1, two = 2, three = 3, four = 4

    var id: Self { self }
    var title: String { "\(rawValue) 行" }
}
