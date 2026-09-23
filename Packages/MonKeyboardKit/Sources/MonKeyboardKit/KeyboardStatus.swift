import Foundation

/// Whether the keyboard is set up, as far as the app can tell.
///
/// iOS offers no API for either question, so both are inferred:
/// - **Enabled**: the system's list of active keyboards (`AppleKeyboards`)
///   names the extension, or the keyboard has reported in (below).
/// - **Full Access**: the keyboard records each appearance in the App Group.
///   Writing there needs Full Access, so a record existing is the proof.
public struct KeyboardStatus: Equatable, Sendable {
    public var isEnabled: Bool
    public var hasFullAccess: Bool

    public init(isEnabled: Bool, hasFullAccess: Bool) {
        self.isEnabled = isEnabled
        self.hasFullAccess = hasFullAccess
    }

    public static let extensionBundleIdentifier = "com.oneline.mongolian.keyboard"
    static let lastSeenKey = "status.keyboardLastSeen"

    /// Called by the keyboard each time it appears. Without Full Access the
    /// shared defaults are unreachable and nothing is written, which is
    /// exactly what the app reads as "no Full Access".
    public static func recordAppearance(hasFullAccess: Bool, in defaults: UserDefaults?) {
        guard hasFullAccess else { return }
        defaults?.set(Date().timeIntervalSince1970, forKey: lastSeenKey)
    }

    /// The app's view of the keyboard's state.
    public static func current(
        systemDefaults: UserDefaults = .standard,
        sharedDefaults: UserDefaults? = AppGroup.sharedDefaults
    ) -> KeyboardStatus {
        let reportedIn = (sharedDefaults?.double(forKey: lastSeenKey) ?? 0) > 0
        let listed = (systemDefaults.array(forKey: "AppleKeyboards") as? [String])?
            .contains { $0.hasPrefix(extensionBundleIdentifier) } ?? false
        return KeyboardStatus(isEnabled: listed || reportedIn, hasFullAccess: reportedIn)
    }
}
