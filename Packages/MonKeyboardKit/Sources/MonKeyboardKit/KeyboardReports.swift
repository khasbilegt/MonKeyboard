import Foundation

/// The keyboard telling a running app that it has just opened, with or without
/// Full Access. Darwin notifications cross the process boundary without the
/// App Group; they carry no data, hence one name per answer. Nothing depends
/// on one arriving: the app also reads the record on becoming active.
public final class KeyboardReports {
    private static let prefix = KeyboardStatus.extensionBundleIdentifier + ".opened."
    private static func name(_ hasFullAccess: Bool) -> String {
        prefix + (hasFullAccess ? "full-access" : "limited")
    }

    static func post(hasFullAccess: Bool) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(name(hasFullAccess) as CFString), nil, nil, true
        )
    }

    private let handler: @MainActor (_ hasFullAccess: Bool) -> Void

    /// Observes until deallocated. `handler` runs on the main actor.
    @MainActor
    public init(handler: @escaping @MainActor (_ hasFullAccess: Bool) -> Void) {
        self.handler = handler
        for hasFullAccess in [true, false] {
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque(),
                { _, observer, name, _, _ in
                    // Darwin notifications arrive on the main run loop of the
                    // thread that registered: the main one.
                    guard let observer, let name else { return }
                    let reports = Unmanaged<KeyboardReports>.fromOpaque(observer).takeUnretainedValue()
                    let full = name.rawValue as String == KeyboardReports.name(true)
                    MainActor.assumeIsolated { reports.handler(full) }
                },
                Self.name(hasFullAccess) as CFString, nil, .deliverImmediately
            )
        }
    }

    deinit {
        CFNotificationCenterRemoveEveryObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), Unmanaged.passUnretained(self).toOpaque()
        )
    }
}
