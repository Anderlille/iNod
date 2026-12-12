import Foundation
import NodeSeekCore
import Testing
@testable import NodeSeekClient

@MainActor
struct DailyAttendanceTests {
    @Test func resetsAtMidnightUTCPlusEight() {
        let midnight = Date(timeIntervalSince1970: 86400 * 20000 - 28800)
        #expect(DailyAttendance.day(midnight.addingTimeInterval(-1)) == 19999)
        #expect(DailyAttendance.day(midnight) == 20000)
    }

    #if DEBUG
    private func session() async throws -> AccountSession {
        let auth = try JSONDecoder().decode(AuthenticationSnapshot.self, from:
            Data(#"{"ready":true,"user":{"id":42,"name":"Reader"}}"#.utf8))
        let store = SiteDataStore(disk: nil) { auth }
        store.responsesForUITests = [:]
        let account = AccountSession(website: store) { force in try await store.bootstrap(force: force) }
        await account.refresh()
        return account
    }

    private let board = "/api/attendance/board?page=1"
    private func record(_ gain: Int?) -> Data {
        let value = gain.map { String($0) } ?? "null"
        return Data(#"{"gain":\#(value),"total":0,"items":[],"hasNext":false}"#.utf8)
    }

    @Test(arguments: [AttendanceSignInMode.fixed, .random])
    func verifiesRewardAndRemembersAccountAcrossLaunches(mode: AttendanceSignInMode) async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = DailyAttendance(defaults: defaults)
        #expect(service.automaticMode(for: 42) == nil)
        defaults.set(true, forKey: DailyAttendance.enabledKey(42))
        defaults.set(mode.rawValue, forKey: DailyAttendance.modeKey(42))
        #expect(service.automaticMode(for: 42) == mode)
        let account = try await session()
        let gain = mode == .fixed ? 5 : 0
        let key = "POST /api/attendance?random=\(mode == .random)"
        account.website.responsesForUITests?[board] = record(nil)
        account.website.responseStepsForUITests[key] = [
            .init(data: Data(#"{"success":true,"current":123}"#.utf8), delayMilliseconds: nil,
                  error: nil, subsequentResponses: [board: record(gain)])
        ]
        let receipt = try await service.signIn(account: account, userID: 42, mode: mode, automatic: true)
        #expect(receipt.gain == gain)
        #expect(!receipt.alreadySigned)
        #expect(account.user?.coins == 123)
        let reopened = DailyAttendance(defaults: defaults)
        #expect(reopened.automaticMode(for: 42) == nil)
        #expect(reopened.automaticMode(for: 42, now: Date.now.addingTimeInterval(86400)) == mode)
        defaults.set(true, forKey: DailyAttendance.enabledKey(43))
        #expect(reopened.automaticMode(for: 43) == .fixed)
    }

    @Test func lostResponseChecksTheRecordWithoutRepeatingTheWrite() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: DailyAttendance.enabledKey(42))
        let service = DailyAttendance(defaults: defaults)
        let account = try await session()
        account.website.responsesForUITests?[board] = record(5)
        account.website.responseStepsForUITests[board] = [
            .init(data: record(nil), delayMilliseconds: nil, error: nil, subsequentResponses: nil)
        ]
        let key = "POST /api/attendance?random=false"
        account.website.responseStepsForUITests[key] = [
            .init(data: nil, delayMilliseconds: nil, error: "连接中断", subsequentResponses: nil),
            .init(data: nil, delayMilliseconds: nil, error: "重复提交", subsequentResponses: nil)
        ]
        let receipt = try await service.signIn(account: account, userID: 42, mode: .fixed, automatic: true)
        #expect(receipt.gain == 5)
        #expect(account.website.responseStepsForUITests[key]?.count == 1)
        #expect(service.automaticMode(for: 42) == nil)
    }

    @Test func alreadySignedNeverSubmitsAnotherRequest() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: DailyAttendance.enabledKey(42))
        let account = try await session()
        account.website.responsesForUITests?[board] = record(0)
        let key = "POST /api/attendance?random=false"
        account.website.responseStepsForUITests[key] = [
            .init(data: nil, delayMilliseconds: nil, error: "unexpected submission", subsequentResponses: nil)
        ]
        let receipt = try await DailyAttendance(defaults: defaults).signIn(
            account: account, userID: 42, mode: .fixed, automatic: true)
        #expect(receipt.alreadySigned)
        #expect(receipt.gain == 0)
        #expect(account.website.responseStepsForUITests[key]?.count == 1)
    }
    #endif
}
