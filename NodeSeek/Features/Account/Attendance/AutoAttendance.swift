import NodeSeekClient
import NodeSeekCore
import SwiftUI

/// Signs in for the reader on their way into the app.
///
/// The site hands out a fixed five drumsticks or a random amount, which is the same choice the
/// attendance card offers by hand. The board reports a gain once today's sign-in has landed, so
/// opening the app again later in the day costs one request and nothing else.
enum AutoAttendance {
    static let enabledKey = "autoAttendanceEnabled"
    static let randomKey = "autoAttendanceRandom"

    @MainActor private static var isRunning = false

    @MainActor
    static func runIfNeeded(account: AccountSession) async {
        guard !isRunning,
              UserDefaults.standard.bool(forKey: enabledKey),
              let userID = account.user?.id else { return }
        isRunning = true
        defer { isRunning = false }

        let random = UserDefaults.standard.bool(forKey: randomKey)
        // A gain means today is already done; nothing to sign in for.
        let loaded: AttendanceBoard? = try? await account.website.account(.attendance(1), userID: userID, force: true)
        guard let board = loaded, board.gain == nil else { return }
        guard let response = try? await account.website.update(.attend(random: random), userID: userID) else { return }
        account.updateCoins(response.current)
        await account.refresh(force: true)
    }
}

/// The switch and mode picker that live on the attendance page.
struct AutoAttendanceSection: View {
    @AppStorage(AutoAttendance.enabledKey) private var isEnabled = false
    @AppStorage(AutoAttendance.randomKey) private var isRandom = false

    private var mode: Binding<AttendanceSignInMode> {
        Binding(
            get: { isRandom ? .random : .fixed },
            set: { isRandom = $0 == .random }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $isEnabled) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("自动签到")
                        .foregroundStyle(Color.seekInk)
                    Text(isEnabled
                         ? "每次进入 App 自动签到，今天已签到就跳过"
                         : "打开后每次进入 App 自动签到")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Color.seekGreen)
            .accessibilityIdentifier("auto-attendance-toggle")

            if isEnabled {
                SeekSegmentedPicker(
                    title: "签到方式",
                    selection: mode,
                    options: AttendanceSignInMode.allCases,
                    label: \.title
                )
                .accessibilityIdentifier("auto-attendance-mode-picker")
            }
        }
        .padding(.vertical, 2)
    }
}
