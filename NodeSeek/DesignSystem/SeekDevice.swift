import SwiftUI
import UIKit

/// Whether the app is running on an iPhone.
///
/// Layout changes that only apply to the iPhone check this, so iPad and Mac keep the wide layouts
/// they already use. Every caller is a view, so reading the device on the main actor is safe.
enum SeekDevice {
    static var isPhone: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        MainActor.assumeIsolated { UIDevice.current.userInterfaceIdiom == .phone }
        #endif
    }
}
