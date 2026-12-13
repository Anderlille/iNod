import UIKit

/// Bounded on-device trace. No post, user, URL or request data is collected.
@MainActor
enum ThreadReturnTrace {
    private static var entries: [String] = []
    private static var sampling: Task<Void, Never>?
    private static weak var lastNavigation: UINavigationController?
    private static weak var modalReader: UIViewController?
    private static weak var feedList: UIScrollView?
    private static var sampleUntil: TimeInterval = 0
    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    static var text: String {
        guard !entries.isEmpty else { return "" }
        return (["Zoom return v3 · iOS \(UIDevice.current.systemVersion) · ms"] + entries).joined(separator: "\n")
    }

    static func trackFeed(_ list: UIScrollView) {
        feedList = list
    }

    static func record(_ event: String) {
        if entries.count >= 250 { entries.removeFirst() }
        entries.append("\(Int(now * 1000)) \(event)")
    }

    static func recordIfSampling(_ event: @autoclosure () -> String) {
        if now < sampleUntil { record(event()) }
    }

    static func observeModal(_ reader: UIViewController, from navigation: UINavigationController) {
        modalReader = reader
        lastNavigation = navigation
        observe(navigation)
    }

    static func observe(_ navigation: UINavigationController?) {
        // A disappearing child can lose its navigationController before the
        // pop completes. Keep sampling the original stack across that handoff.
        if let navigation, navigation.tabBarController != nil {
            lastNavigation = navigation
        } else if navigation == nil {
            record("child detached; previous stack available=\(lastNavigation != nil)")
        }
        let start = now
        sampleUntil = start + 4
        record("at event: \(snapshot())")
        if sampling != nil { return }
        sampling = Task { @MainActor in
            defer {
                sampling = nil
                record("sampling ended")
            }
            var last = start
            var previous = ""
            while !Task.isCancelled {
                let time = now
                let gap = Int((time - last) * 1000)
                last = time
                if gap >= 150 { record("main sample gap \(gap)ms") }
                let state = snapshot()
                if state != previous {
                    record(state)
                    previous = state
                }
                if time >= sampleUntil { return }
                // Sampling is independent of navigation and never gates rendering or input.
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
    }

    private static func snapshot() -> String {
        if let reader = modalReader, reader.presentingViewController != nil {
            let transition = reader.transitionCoordinator
            return "UIKit presented=\(reader.viewIfLoaded?.window != nil) dismissing=\(reader.isBeingDismissed) transition=\(transition != nil) interactive=\(transition?.isInteractive == true)"
        }
        guard let nav = lastNavigation else { return "stack unavailable" }
        guard let window = nav.viewIfLoaded?.window else { return "stack off window" }
        guard window.windowScene?.activationState == .foregroundActive else { return "scene inactive" }
        guard let tabs = nav.tabBarController else { return "tab controller unavailable" }
        let root = nav.viewControllers.first
        let coordinator = nav.transitionCoordinator
        let direction: String
        if let coordinator {
            if coordinator.viewController(forKey: .from) === root { direction = "fromFeed" }
            else if coordinator.viewController(forKey: .to) === root { direction = "toFeed" }
            else { direction = "other" }
        } else { direction = "none" }
        let bar = tabs.tabBar
        let frame = bar.convert(bar.bounds, to: window)
        let visible = !tabs.isTabBarHidden && !bar.isHidden && bar.alpha > 0 && window.bounds.intersects(frame)
        let active = nav.view.isUserInteractionEnabled && nav.topViewController?.viewIfLoaded?.isUserInteractionEnabled == true
        let edge = nav.interactivePopGestureRecognizer?.state.rawValue ?? -1
        let atRoot = nav.topViewController === root
        let state = "root=\(atRoot) transition=\(direction) interactive=\(coordinator?.isInteractive == true) edge=\(edge) tab=\(visible) interaction=\(active)"
        guard atRoot else { return state }
        guard let list = feedList, list.window === window, let rootView = root?.viewIfLoaded,
              list.isDescendant(of: rootView) else { return state + " feed=unavailable" }
        // Probe routing without dispatching a touch or adding a competing recognizer.
        let visibleRect = list.convert(list.bounds, to: window).intersection(window.bounds)
        guard !visibleRect.isEmpty else { return state + " feed=offscreen" }
        let point = CGPoint(x: visibleRect.midX, y: visibleRect.midY)
        let hit = window.hitTest(point, with: nil)
        let reachesList = hit === list || hit?.isDescendant(of: list) == true
        let pan = list.panGestureRecognizer
        return state + " scroll=\(list.isScrollEnabled) pan=\(pan.isEnabled)/\(pan.state.rawValue) hitFeed=\(reachesList)"
    }
}
