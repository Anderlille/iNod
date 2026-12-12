import NodeSeekClient
import NodeSeekCore
import SwiftUI

struct AutomaticAttendance: ViewModifier {
    let online: Bool
    @Environment(AccountSession.self) private var account
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var notice: Notice?

    private struct Notice: Identifiable {
        let id = UUID()
        let revision: Int
        let message: String
        let success: Bool
    }

    func body(content: Content) -> some View {
        content
            .task(id: "\(phase.isPollingActive)|\(online)|\(account.revision)") {
                guard phase.isPollingActive, let userID = account.user?.id,
                      account.attendance.automaticMode(for: userID) != nil else { return }
                let revision = account.revision
                do {
                    if !online {
                        try await Task.sleep(for: .seconds(2))
                        guard account.revision == revision else { return }
                        notice = Notice(revision: revision, message: "自动签到待联网 · 恢复连接后再试", success: false)
                        return
                    }
                    // Let the foreground account check settle; refresh joins any in-flight check.
                    try await Task.sleep(for: .milliseconds(350))
                    // A previous activation may still be waiting for a submitted request to finish.
                    while account.attendance.signing[userID] != nil {
                        try await Task.sleep(for: .milliseconds(250))
                    }
                    guard account.revision == revision,
                          account.attendance.automaticMode(for: userID) != nil else { return }
                    await account.refresh(force: account.failure?.canRetryRead == true)
                    try Task.checkCancellation()
                    guard account.revision == revision, account.user?.id == userID,
                          let mode = account.attendance.automaticMode(for: userID) else { return }
                    if let failure = account.failure {
                        notice = Notice(revision: revision, message: "自动签到未完成 · \(failure.title)", success: false)
                        return
                    }
                    let receipt = try await account.attendance.signIn(account: account, userID: userID,
                                                                      mode: mode, automatic: true)
                    let title = receipt.alreadySigned ? "今日已签到" : "签到成功"
                    notice = Notice(revision: revision, message: "\(title) · \(receipt.gain) 个鸡腿", success: true)
                } catch is CancellationError { }
                catch {
                    guard !Task.isCancelled, account.revision == revision else { return }
                    let failure = LoadFailure(error)
                    let message = failure.canRetryRead ? "自动签到未确认 · 请检查网络" : "自动签到未确认 · \(failure.message)"
                    notice = Notice(revision: revision, message: message, success: false)
                }
            }
            .overlayPreferenceValue(FeedSearchBounds.self) { bounds in
                if let notice, notice.revision == account.revision {
                    GeometryReader { proxy in
                        // Reserve the standard toolbar height even while the feed is mounting.
                        let top = max(64, (bounds.map { proxy[$0].maxY } ?? 0) + 8)
                        toast(notice)
                            .frame(maxWidth: .infinity)
                            .padding(.top, top)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                    .task(id: notice.id) {
                        do { try await Task.sleep(for: .seconds(notice.success ? 3 : 5)) } catch { return }
                        if self.notice?.id == notice.id { self.notice = nil }
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: notice?.id)
    }

    private func toast(_ notice: Notice) -> some View {
        HStack(spacing: 5) {
            if notice.success {
                Image(.inkAttended).foregroundStyle(Color.seekGreen)
            }
            Text(notice.message)
                .multilineTextAlignment(.center)
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, 12).padding(.vertical, 7)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .padding(.horizontal, 20)
        .accessibilityIdentifier("attendance-toast")
    }
}
