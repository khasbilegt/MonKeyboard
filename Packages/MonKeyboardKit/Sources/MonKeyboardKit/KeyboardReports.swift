import Foundation
import notify

/// The keyboard telling a running app that it has just opened, with or without
/// Full Access. Darwin notifications cross the process boundary without the
/// App Group; they carry no data, hence one name per answer. Nothing depends
/// on one arriving: the app also reads the record and the last answer on
/// becoming active.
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
        answer.leave(hasFullAccess)
    }

    private static let answer = Answer(name: prefix + "answer")

    /// What the keyboard said when it last opened, for an app that was not
    /// running to hear it; nil if the keyboard is not loaded any more.
    public static func lastAnswer() -> Bool? { Answer.read(prefix + "answer") }

    /// A Darwin notification's state: a number that outlasts the posting, for
    /// as long as a process is registered for the name. Here that is the
    /// keyboard, which iOS ends when Full Access is switched, so an answer that
    /// can be read is never out of date.
    final class Answer: Sendable {
        private let token: Int32?

        init(name: String) {
            var token: Int32 = 0
            self.token = notify_register_check(name, &token) == NOTIFY_STATUS_OK ? token : nil
        }

        deinit { if let token { notify_cancel(token) } }

        func leave(_ hasFullAccess: Bool) {
            if let token { notify_set_state(token, hasFullAccess ? 1 : 2) }
        }

        /// Registers only to read: the reader must not keep the answer alive.
        static func read(_ name: String) -> Bool? {
            var token: Int32 = 0, state: UInt64 = 0
            guard notify_register_check(name, &token) == NOTIFY_STATUS_OK else { return nil }
            defer { notify_cancel(token) }
            guard notify_get_state(token, &state) == NOTIFY_STATUS_OK, state != 0 else { return nil }
            return state == 1
        }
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
