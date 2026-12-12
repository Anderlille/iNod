import Foundation
import NodeSeekCore
import Observation

@MainActor @Observable
public final class DailyAttendance {
    public static func enabledKey(_ id: Int) -> String { "attendance.enabled.\(id)" }
    public static func modeKey(_ id: Int) -> String { "attendance.mode.\(id)" }
    private let defaults: UserDefaults
    public private(set) var signing: [Int: AttendanceSignInMode] = [:]
    public private(set) var boardRevision = 0

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // The local day is a fast path only. Always ask the server before submitting.
    static func day(_ date: Date) -> Int {
        Int(floor((date.timeIntervalSince1970 + 8 * 3600) / 86400))
    }

    public func automaticMode(for id: Int, now: Date = .now) -> AttendanceSignInMode? {
        guard defaults.bool(forKey: Self.enabledKey(id)),
              defaults.integer(forKey: "attendance.confirmed.\(id)") != Self.day(now) else { return nil }
        return AttendanceSignInMode(rawValue: defaults.string(forKey: Self.modeKey(id)) ?? "") ?? .fixed
    }

    public struct Receipt {
        public let gain: Int
        public let alreadySigned: Bool
    }

    /// Both entry points share this lock. If the POST response is lost, only re-read the board.
    public func signIn(account: AccountSession, userID: Int, mode: AttendanceSignInMode,
                       automatic: Bool) async throws -> Receipt {
        let revision = account.revision
        let today = Self.day(.now)
        func checkOwner() throws {
            try Task.checkCancellation()
            guard account.revision == revision, account.user?.id == userID,
                  !account.isSigningOut, Self.day(.now) == today else { throw CancellationError() }
        }
        func board() async throws -> AttendanceBoard {
            try checkOwner()
            let result: AttendanceBoard = try await account.website.account(.attendance(1), userID: userID, force: true)
            try checkOwner()
            return result
        }
        func confirmed(_ gain: Int, already: Bool) -> Receipt {
            defaults.set(today, forKey: "attendance.confirmed.\(userID)")
            boardRevision += 1
            return Receipt(gain: gain, alreadySigned: already)
        }
        try checkOwner()
        guard signing[userID] == nil else { throw CancellationError() }
        if automatic && automaticMode(for: userID) != mode { throw CancellationError() }
        signing[userID] = mode
        defer { signing[userID] = nil }
        if let gain = try await board().gain { return confirmed(gain, already: true) }
        if automatic && automaticMode(for: userID) != mode { throw CancellationError() }

        let sentKey = "attendance.accepted.\(userID)"
        var sendFailure: (any Error)?
        if defaults.integer(forKey: sentKey) != today {
            do {
                let response = try await account.website.update(.attend(random: mode == .random), userID: userID)
                guard response.success else { throw SiteError.message(response.message ?? "签到失败") }
                defaults.set(today, forKey: sentKey)
                try checkOwner()
                account.updateCoins(response.current)
            } catch is CancellationError { throw CancellationError() }
            catch { sendFailure = error }
        }
        if let gain = try await board().gain { return confirmed(gain, already: false) }
        try await Task.sleep(for: .milliseconds(800))
        if let gain = try await board().gain { return confirmed(gain, already: false) }
        if let sendFailure { throw sendFailure }
        throw SiteError.message("签到已提交，奖励待确认，请稍后查看每日签到。")
    }
}
