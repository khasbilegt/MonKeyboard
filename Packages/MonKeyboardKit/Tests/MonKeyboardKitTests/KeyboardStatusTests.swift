import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct KeyboardStatusTests {
    private func defaults() -> UserDefaults {
        let name = "KeyboardStatusTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func nothingKnownMeansNotSetUp() {
        for keyboards in [nil, [], ["en_US@sw=QWERTY;hw=Automatic"]] as [[String]?] {
            #expect(KeyboardStatus.inferred(keyboards: keyboards, hasRecord: false)
                    == KeyboardStatus(isEnabled: false, hasFullAccess: false))
        }
    }

    /// The record outlives the keyboard: removed in Settings, it is off.
    @Test func aRemovedKeyboardIsOffWhateverItRecorded() {
        #expect(KeyboardStatus.inferred(keyboards: ["en_US@sw=QWERTY;hw=Automatic"], hasRecord: true)
                == KeyboardStatus(isEnabled: false, hasFullAccess: false))
    }

    /// Listed among the system's keyboards, but never reported in: enabled,
    /// and Full Access unknown, so treated as not granted.
    @Test func listedKeyboardIsEnabledWithoutFullAccess() {
        let system = defaults()
        system.set(["en_US@sw=QWERTY;hw=Automatic", "com.oneline.mongolian.keyboard"],
                   forKey: "AppleKeyboards")
        let status = KeyboardStatus.current(systemDefaults: system, sharedDefaults: defaults(), lastAnswer: nil)
        #expect(status == KeyboardStatus(isEnabled: true, hasFullAccess: false))
    }

    /// A report can only be written with Full Access, and implies enabled.
    @Test func reportingInMeansEnabledWithFullAccess() {
        let shared = defaults()
        KeyboardStatus.recordAppearance(hasFullAccess: true, in: shared)
        #expect((shared.double(forKey: KeyboardStatus.lastSeenKey)) > 0)
        #expect(KeyboardStatus.inferred(keyboards: nil, hasRecord: true)
                == KeyboardStatus(isEnabled: true, hasFullAccess: true))
    }

    @Test func withoutFullAccessNothingIsRecorded() {
        let shared = defaults()
        KeyboardStatus.recordAppearance(hasFullAccess: false, in: shared)
        #expect(!KeyboardStatus.current(systemDefaults: defaults(), sharedDefaults: shared, lastAnswer: nil).hasFullAccess)
    }

    /// Full Access taken back: the old record must not vouch for it.
    @Test func forgettingFullAccessUndoesTheRecord() {
        let shared = defaults()
        KeyboardStatus.recordAppearance(hasFullAccess: true, in: shared)
        KeyboardStatus.forgetFullAccess(in: shared)
        #expect(!KeyboardStatus.current(systemDefaults: defaults(), sharedDefaults: shared, lastAnswer: nil).hasFullAccess)
    }

    /// Full Access taken back while the app was closed: what the keyboard said
    /// since then counts for more than its old record.
    @Test func theLastAnswerOverrulesTheRecord() {
        let system = defaults(), shared = defaults()
        system.set(["com.oneline.mongolian.keyboard"], forKey: "AppleKeyboards")
        shared.set(1.0, forKey: KeyboardStatus.lastSeenKey)
        func status(_ answer: Bool?) -> KeyboardStatus {
            .current(systemDefaults: system, sharedDefaults: shared, lastAnswer: answer)
        }
        #expect(status(nil).hasFullAccess)
        #expect(!status(false).hasFullAccess)
        shared.removeObject(forKey: KeyboardStatus.lastSeenKey)
        #expect(status(true).hasFullAccess)
    }

    /// It can be read later, but only while the keyboard is loaded.
    @Test func anAnswerLastsAsLongAsTheKeyboard() {
        let name = "KeyboardStatusTests.\(UUID().uuidString)"
        #expect(KeyboardReports.Answer.read(name) == nil)
        var keyboard: KeyboardReports.Answer? = .init(name: name)
        #expect(KeyboardReports.Answer.read(name) == nil)
        keyboard?.leave(false)
        #expect(KeyboardReports.Answer.read(name) == false)
        keyboard?.leave(true)
        #expect(KeyboardReports.Answer.read(name) == true)
        keyboard = nil
        #expect(KeyboardReports.Answer.read(name) == nil)
    }

    /// The app hears about the keyboard opening while it is on screen.
    @Test @MainActor func aRunningAppHearsTheKeyboardOpen() async throws {
        var heard: [Bool] = []
        let reports = KeyboardReports { heard.append($0) }
        KeyboardStatus.recordAppearance(hasFullAccess: true, in: nil)
        KeyboardStatus.recordAppearance(hasFullAccess: false, in: nil)
        for _ in 0..<100 where !(heard.contains(true) && heard.contains(false)) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(heard.contains(true) && heard.contains(false))
        withExtendedLifetime(reports) {}
    }
}
