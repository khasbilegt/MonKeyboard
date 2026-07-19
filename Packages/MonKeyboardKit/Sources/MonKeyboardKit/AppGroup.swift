import Foundation

/// Constants shared between the container app and the keyboard extension.
public enum AppGroup {
    public static let identifier = "group.com.oneline.monkeyboard"

    /// Shared container URL. `nil` in the keyboard extension when the user
    /// has not granted Full Access.
    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    public static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: identifier)
    }
}
