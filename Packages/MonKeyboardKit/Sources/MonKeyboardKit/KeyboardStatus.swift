import Foundation

/// Whether the keyboard is set up, as far as the app can tell.
///
/// iOS offers no API for either question, so both are inferred:
/// - **Enabled**: the system's list of active keyboards (`AppleKeyboards`)
///   names the extension, or the keyboard has reported in (below).
/// - **Full Access**: the keyboard records each appearance in the App Group.
///   Writing there needs Full Access, so a record existing is the proof. So
///   the switch in Settings shows up only once the keyboard has next opened;
///   `KeyboardReports` tells a running app the moment it does.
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
    ///
    /// "No Full Access" makes a running app drop its record, so it is only
    /// announced when the App Group is out of reach too, not on the system's
    /// flag alone.
    public static func recordAppearance(
        hasFullAccess: Bool, in defaults: UserDefaults?, groupIsReachable: Bool = AppGroup.containerURL != nil
    ) {
        guard hasFullAccess || !groupIsReachable else { return }
        if hasFullAccess { defaults?.set(Date().timeIntervalSince1970, forKey: lastSeenKey) }
        KeyboardReports.post(hasFullAccess: hasFullAccess)
    }

    /// Called by the app when the keyboard says it opened without Full
    /// Access: the user has taken it back, and the old record, which the
    /// keyboard can no longer reach, would claim otherwise for good.
    public static func forgetFullAccess(in defaults: UserDefaults?) {
        defaults?.removeObject(forKey: lastSeenKey)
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
