import Foundation

/// Whether the keyboard is set up, as far as the app can tell.
///
/// iOS offers no API for either question, so both are inferred:
/// - **Enabled**: the system's list of active keyboards (`AppleKeyboards`)
///   names the extension. Only without a list does its own record (below)
///   count: that outlives the keyboard's removal.
/// - **Full Access**: the keyboard records each appearance with it in the App
///   Group. Without Full Access it cannot take the record back, but it can
///   still say so (`KeyboardReports`), and that counts for more. Either way
///   the switch in Settings shows up only once the keyboard has next opened.
public struct KeyboardStatus: Equatable, Sendable {
    public var isEnabled: Bool
    public var hasFullAccess: Bool

    public init(isEnabled: Bool, hasFullAccess: Bool) {
        self.isEnabled = isEnabled
        self.hasFullAccess = hasFullAccess
    }

    public static let extensionBundleIdentifier = "com.oneline.mongolian.keyboard"
    static let lastSeenKey = "status.keyboardLastSeen"

    /// Called by the keyboard each time it appears. Without Full Access
    /// nothing is written, only announced. The system's flag decides, not
    /// whether the App Group can be reached: iOS gives its address either way.
    public static func recordAppearance(hasFullAccess: Bool, in defaults: UserDefaults?) {
        if hasFullAccess { defaults?.set(Date().timeIntervalSince1970, forKey: lastSeenKey) }
        KeyboardReports.post(hasFullAccess: hasFullAccess)
    }

    /// Called by the app when the keyboard says it opened without Full
    /// Access, or is gone: the old record, which the keyboard can no longer
    /// reach, would claim otherwise for good.
    public static func forgetFullAccess(in defaults: UserDefaults?) {
        defaults?.removeObject(forKey: lastSeenKey)
    }

    /// The app's view of the keyboard's state.
    public static func current(
        systemDefaults: UserDefaults = .standard,
        sharedDefaults: UserDefaults? = AppGroup.sharedDefaults,
        lastAnswer: Bool? = KeyboardReports.lastAnswer()
    ) -> KeyboardStatus {
        inferred(keyboards: systemDefaults.array(forKey: "AppleKeyboards") as? [String],
                 hasRecord: lastAnswer ?? ((sharedDefaults?.double(forKey: lastSeenKey) ?? 0) > 0))
    }

    static func inferred(keyboards: [String]?, hasRecord: Bool) -> KeyboardStatus {
        let isEnabled = keyboards?.contains { $0.hasPrefix(extensionBundleIdentifier) } ?? hasRecord
        return KeyboardStatus(isEnabled: isEnabled, hasFullAccess: isEnabled && hasRecord)
    }
}
