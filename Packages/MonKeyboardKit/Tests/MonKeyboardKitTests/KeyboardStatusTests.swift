import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct KeyboardStatusTests {
    private func defaults() -> UserDefaults {
        let name = "KeyboardStatusTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func nothingKnownMeansNotSetUp() {
        let status = KeyboardStatus.current(systemDefaults: defaults(), sharedDefaults: defaults())
        #expect(status == KeyboardStatus(isEnabled: false, hasFullAccess: false))
    }

    /// Listed among the system's keyboards, but never reported in: enabled,
    /// and Full Access unknown, so treated as not granted.
    @Test func listedKeyboardIsEnabledWithoutFullAccess() {
        let system = defaults()
        system.set(["en_US@sw=QWERTY;hw=Automatic", "com.oneline.mongolian.keyboard"],
                   forKey: "AppleKeyboards")
        let status = KeyboardStatus.current(systemDefaults: system, sharedDefaults: defaults())
        #expect(status == KeyboardStatus(isEnabled: true, hasFullAccess: false))
    }

    /// A report can only be written with Full Access, and implies enabled.
    @Test func reportingInMeansEnabledWithFullAccess() {
        let shared = defaults()
        KeyboardStatus.recordAppearance(hasFullAccess: true, in: shared)
        let status = KeyboardStatus.current(systemDefaults: defaults(), sharedDefaults: shared)
        #expect(status == KeyboardStatus(isEnabled: true, hasFullAccess: true))
    }

    @Test func withoutFullAccessNothingIsRecorded() {
        let shared = defaults()
        KeyboardStatus.recordAppearance(hasFullAccess: false, in: shared)
        #expect(!KeyboardStatus.current(systemDefaults: defaults(), sharedDefaults: shared).hasFullAccess)
    }

    /// Full Access taken back: the old record must not vouch for it.
    @Test func forgettingFullAccessUndoesTheRecord() {
        let shared = defaults()
        KeyboardStatus.recordAppearance(hasFullAccess: true, in: shared)
        KeyboardStatus.forgetFullAccess(in: shared)
        #expect(!KeyboardStatus.current(systemDefaults: defaults(), sharedDefaults: shared).hasFullAccess)
    }

    /// The app hears about the keyboard opening while it is on screen.
    @Test @MainActor func aRunningAppHearsTheKeyboardOpen() async throws {
        var heard: [Bool] = []
        let reports = KeyboardReports { heard.append($0) }
        KeyboardStatus.recordAppearance(hasFullAccess: true, in: nil)
        KeyboardStatus.recordAppearance(hasFullAccess: false, in: nil, groupIsReachable: false)
        for _ in 0..<100 where !(heard.contains(true) && heard.contains(false)) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(heard.contains(true) && heard.contains(false))
        withExtendedLifetime(reports) {}
    }
}
