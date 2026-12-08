import Foundation

/// Temporary in-memory diagnostics for the interactive zoom return, exported manually from Settings.
@MainActor
enum ZoomDiagnosticLog {
    private static var entries: [String] = []
    private static let limit = 200

    static func record(_ entry: String) {
        if entries.count >= limit { entries.removeFirst(entries.count - limit + 1) }
        entries.append(entry)
    }

    static var text: String {
        entries.isEmpty
            ? "暂无 Zoom 诊断。请先打开首页帖子并立即右滑返回，复现后不要退出 App，再回到这里复制。"
            : entries.joined(separator: "\n")
    }
}
