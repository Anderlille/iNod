import Foundation
import WebKit

/// Only used inside shared read tasks. Never replay a mutation after a lost response.
enum ReadRecovery {
    static func terminated(_ error: any Error) -> Bool {
        let failure = error as NSError
        return failure.domain == WKError.errorDomain && failure.code == WKError.Code.webContentProcessTerminated.rawValue
    }

    static func transient(_ error: any Error) -> Bool {
        guard let code = LoadFailure.connectionCode(of: error) else { return false }
        switch code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut,
             .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed:
            return true
        default:
            return false
        }
    }

    @MainActor
    static func read<Value>(
        sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        _ operation: @MainActor () async throws -> Value
    ) async throws -> Value {
        let delays: [Duration] = [.milliseconds(500), .milliseconds(1500)]
        var rebuilt = false
        var attempt = 0
        while true {
            try Task.checkCancellation()
            do { return try await operation() }
            catch {
                try Task.checkCancellation()
                guard attempt < delays.count else { throw error }
                if terminated(error), !rebuilt {
                    rebuilt = true
                } else if !transient(error) {
                    throw error
                }
                try await sleep(delays[attempt])
                attempt += 1
            }
        }
    }
}
