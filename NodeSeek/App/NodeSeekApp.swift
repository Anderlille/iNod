import NodeSeekClient
import Network
import SwiftUI

extension EnvironmentValues {
    @Entry var readRecoveryID = 0
}

@main
struct NodeSeekApp: App {
    @State private var account = makeAccount()
    @State private var pathAvailable = true
    @State private var readRecoveryID = 0
    @State private var pageRefresh = PageRefreshController()
    @State private var macToolbar = MacToolbarModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = AppAppearance.system
    #if targetEnvironment(macCatalyst)
    @State private var updater = MacUpdater()
    #endif

    private static func makeAccount() -> AccountSession {
        #if DEBUG
        if let fixture = ProcessInfo.processInfo.environment["NODESEEK_UI_TEST_WEBSITE"] {
            do { return try AccountSession.fixtureForUITests(fixture) }
            catch { preconditionFailure("Invalid UI test website fixture: \(error)") }
        }
        if ProcessInfo.processInfo.arguments.contains("--ui-test-offline") {
            return AccountSession.offlineForUITests()
        }
        #endif
        return AccountSession()
    }

    var body: some Scene {
        let online = scenePhase.isPollingActive && pathAvailable
        WindowGroup {
            RootView()
                .modifier(UITestDynamicTypeModifier())
                .modifier(AutomaticAttendance(online: online))
                .environment(account)
                .environment(\.readRecoveryID, readRecoveryID)
                .environment(\.pageRefresh, pageRefresh)
                .tint(.seekButtonIcon)
                .preferredColorScheme(appearance.colorScheme)
                .task {
                    let monitor = NWPathMonitor()
                    let (changes, updates) = AsyncStream<Bool>.makeStream()
                    monitor.pathUpdateHandler = { path in updates.yield(path.status != .unsatisfied) }
                    monitor.start(queue: DispatchQueue(label: "iNod.network"))
                    defer { monitor.cancel() }
                    for await available in changes { pathAvailable = available }
                }
                .task(id: "\(online)|\(account.revision)") {
                    guard online, account.isLoggedIn else { return }
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                    while !Task.isCancelled {
                        let succeeded = await account.inbox.refreshUnread()
                        do { try await Task.sleep(for: .seconds(succeeded ? 5 : 30)) } catch { return }
                    }
                }
                .task(id: "\(scenePhase.isPollingActive)|\(pathAvailable)") {
                    guard online else {
                        // A cold offline launch still needs a definite sign-in status or error.
                        if scenePhase.isPollingActive && !account.hasLoaded { await account.refresh() }
                        return
                    }
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                    let recovering = account.hasLoaded || account.failure != nil
                    await account.refresh(force: account.failure?.canRetryRead == true)
                    // An offline cold launch has no user ID yet, so a login-only timer can't recover it.
                    for delay in [10, 30] {
                        guard !account.hasLoaded, account.failure?.canRetryRead == true else { break }
                        do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                        guard !Task.isCancelled, !account.hasLoaded else { break }
                        await account.refresh(force: true)
                    }
                    guard !Task.isCancelled else { return }
                    if recovering && account.failure == nil { readRecoveryID += 1 }
                    while !Task.isCancelled {
                        do { try await Task.sleep(for: .seconds(300)) } catch { return }
                        guard !Task.isCancelled else { return }
                        if account.isLoggedIn { await account.refresh() }
                    }
                }
                #if targetEnvironment(macCatalyst)
                .environment(macToolbar)
                .macWindowToolbar(macToolbar)
                // Narrower than this, the feed's search bar and the thread's cards start to crowd.
                .frame(minWidth: 400, minHeight: 560)
                .modifier(MacUpdatePrompts(updater: updater))
                .task(id: scenePhase.isPollingActive) {
                    if scenePhase.isPollingActive { await updater.checkWhileActive() }
                }
                #endif
        }
        #if targetEnvironment(macCatalyst)
        .windowResizability(.contentMinSize)
        #endif
        // One window is enough, and ⌘N starts a new post instead of opening another window.
        .commands {
            #if targetEnvironment(macCatalyst)
            CommandGroup(after: .appInfo) {
                Button("检查更新…") { Task { await updater.check(manual: true) } }
                    .disabled(updater.busy || updater.prompt != nil)
            }
            // The Mac has no in-page new post or reply buttons; their shortcuts follow the sidebar and toolbar.
            CommandGroup(replacing: .newItem) {
                Button("发布帖子") { macToolbar.requestCompose() }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("帖子") {
                MacToolbarCommandButton(model: macToolbar, title: "回复", itemID: MacToolbarItem.replyID, section: .trailing)
                    .keyboardShortcut("r", modifiers: .command)
                MacToolbarCommandButton(model: macToolbar, title: "收藏", itemID: MacToolbarItem.collectionID, section: .trailing)
            }
            #else
            CommandGroup(replacing: .newItem) { }
            #endif
            CommandGroup(after: .toolbar) {
                RefreshCommandButton(pageRefresh: pageRefresh)
            }
        }
    }
}

#if targetEnvironment(macCatalyst)
/// A menu bar command that runs the matching toolbar button, and is unavailable while no page shows one.
private struct MacToolbarCommandButton: View {
    let model: MacToolbarModel
    let title: String
    let itemID: String
    let section: MacToolbarSection

    var body: some View {
        let item = model.item(itemID, in: section)
        Button(item?.label ?? title) { model.perform(itemID, in: section) }
            .disabled(item == nil)
    }
}
#endif

private struct RefreshCommandButton: View {
    let pageRefresh: PageRefreshController

    var body: some View {
        Button("刷新") {
            Task { await pageRefresh.refresh() }
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])
        .disabled(!pageRefresh.canRefresh)
    }
}

private struct UITestDynamicTypeModifier: ViewModifier {
    #if DEBUG
    private var overrideSize: DynamicTypeSize? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-UIPreferredContentSizeCategoryName"),
              arguments.indices.contains(index + 1) else {
            return nil
        }
        let raw = arguments[index + 1]
        if let mapped = DynamicTypeSize(UIContentSizeCategory(rawValue: raw)) {
            return mapped
        }
        switch raw {
        case "UICTContentSizeCategoryAccessibilityMedium": return .accessibility1
        case "UICTContentSizeCategoryAccessibilityLarge": return .accessibility2
        case "UICTContentSizeCategoryAccessibilityExtraLarge": return .accessibility3
        case "UICTContentSizeCategoryAccessibilityExtraExtraLarge": return .accessibility4
        case "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge": return .accessibility5
        default: return nil
        }
    }
    #endif

    func body(content: Content) -> some View {
        #if DEBUG
        if let size = overrideSize {
            content.dynamicTypeSize(size)
        } else {
            content
        }
        #else
        content
        #endif
    }
}
