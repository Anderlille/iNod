import UIKit

/// Bounded on-device trace. No post, user, URL or request data is collected.
@MainActor
enum ThreadReturnTrace {
    private static var entries: [String] = []
    private static var sampling: Task<Void, Never>?
    private static var lastSample: TimeInterval?
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    static var text: String { entries.joined(separator: "\n") }

    static func record(_ event: String) {
        if entries.count >= 100 { entries.removeFirst() }
        entries.append("\(Int(now * 1000)) \(event)")
    }

    static func observe(_ navigation: UINavigationController?) {
        sampling?.cancel()
        guard let navigation else {
            lastSample = nil
            return
        }
        let start = now
        if let lastSample, start - lastSample >= 0.15 {
            record("main sample gap \(Int((start - lastSample) * 1000))ms")
        }
        lastSample = start
        sampling = Task { @MainActor [weak navigation] in
            defer { if !Task.isCancelled { lastSample = nil } }
            var last = start
            var previous = ""
            while !Task.isCancelled {
                guard let nav = navigation, let tabs = nav.tabBarController,
                      let window = nav.viewIfLoaded?.window, window.windowScene?.activationState == .foregroundActive
                else { return }
                let time = now
                let gap = Int((time - last) * 1000)
                last = time
                lastSample = time
                if gap >= 150 { record("main sample gap \(gap)ms") }
                let root = nav.topViewController === nav.viewControllers.first
                let bar = tabs.tabBar
                let frame = bar.convert(bar.bounds, to: window)
                let visible = !tabs.isTabBarHidden && !bar.isHidden && bar.alpha > 0 && window.bounds.intersects(frame)
                let active = nav.view.isUserInteractionEnabled && nav.topViewController?.viewIfLoaded?.isUserInteractionEnabled == true
                let state = "root=\(root) transition=\(nav.transitionCoordinator != nil) tab=\(visible) interaction=\(active)"
                if state != previous {
                    record(state)
                    previous = state
                }
                if time - start >= 3 { return }
                // Sampling is independent of navigation and never gates rendering or input.
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
    }
}
