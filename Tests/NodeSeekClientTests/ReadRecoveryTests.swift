import Foundation
import NodeSeekCore
import Testing
import WebKit
@testable import NodeSeekClient

@MainActor
struct ReadRecoveryTests {
    @Test func onlyTransientNetworkFailuresResumeWhenConnectivityReturns() {
        let wrapped = NSError(domain: "WebKitErrorDomain", code: 102,
                              userInfo: [NSUnderlyingErrorKey: URLError(.networkConnectionLost)])
        #expect(LoadFailure(wrapped).canRetryRead)
        #expect(!LoadFailure(URLError(.serverCertificateUntrusted)).canRetryRead)
        #expect(!LoadFailure(SiteError.verificationRequired).canRetryRead)
    }

    @Test func lostWriteResponseIsNeverReplayed() async throws {
        let data = Data(#"{"ready":true,"user":{"id":42,"name":"Test user"}}"#.utf8)
        let snapshot = try JSONDecoder().decode(AuthenticationSnapshot.self, from: data)
        let store = SiteDataStore(disk: nil) { snapshot }
        _ = try await store.bootstrap()
        var sends = 0
        do {
            let _: Bool = try await store.write(path: "/test", userID: 42, postID: nil) {
                sends += 1
                throw URLError(.networkConnectionLost)
            }
            Issue.record("Expected a lost response")
        } catch {
            #expect((error as? URLError)?.code == .networkConnectionLost)
            #expect(sends == 1)
        }
    }

    @Test func recoversAfterTwoTransientFailures() async throws {
        var delays: [Duration] = []
        var calls = 0
        let value = try await ReadRecovery.read(sleep: { delays.append($0) }) {
            calls += 1
            if calls == 1 { throw URLError(.networkConnectionLost) }
            if calls == 2 { throw URLError(.cannotConnectToHost) }
            return 42
        }
        #expect(value == 42)
        #expect(calls == 3)
        #expect(delays == [.milliseconds(500), .milliseconds(1500)])
    }

    @Test func limitsAndExclusions() async {
        let cases: [(any Error, Int)] = [
            (URLError(.notConnectedToInternet), 3),
            (URLError(.timedOut), 3),
            (NSError(domain: WKError.errorDomain, code: WKError.Code.webContentProcessTerminated.rawValue), 2),
            (URLError(.serverCertificateUntrusted), 1),
            (SiteError.httpStatus(429), 1),
            (SiteError.verificationRequired, 1),
            (CancellationError(), 1)
        ]
        for (failure, expected) in cases {
            var calls = 0
            do {
                try await ReadRecovery.read(sleep: { _ in }) { () -> Void in
                    calls += 1
                    throw failure
                }
                Issue.record("Expected a failed read")
            } catch {
                #expect(calls == expected)
                #expect((error as NSError).code == (failure as NSError).code)
            }
        }
    }

    @Test func cancellationDuringBackoffStopsTheRead() async {
        var calls = 0
        do {
            try await ReadRecovery.read(sleep: { _ in throw CancellationError() }) { () -> Void in
                calls += 1
                throw URLError(.networkConnectionLost)
            }
            Issue.record("Expected cancellation")
        } catch {
            #expect(error is CancellationError)
            #expect(calls == 1)
        }
    }
}
