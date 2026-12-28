import Testing
@testable import MonKeyboardKit

/// The sequences are the ones logged from the real extension on iOS 27.
@Suite("Light or dark keys")
struct ThemeTrackerTests {
    @Test("A default field follows the view")
    func defaultField() {
        var tracker = ThemeTracker()
        #expect(tracker.resolve(field: nil, view: .light) == .light)
        #expect(tracker.resolve(field: nil, view: .dark) == .dark)
        #expect(tracker.resolve(field: nil, view: .light) == .light)
    }

    @Test("The phone changes theme while the keyboard is open")
    func themeChangesWhileOpen() {
        var tracker = ThemeTracker()
        _ = tracker.resolve(field: nil, view: .light)
        #expect(tracker.resolve(field: .light, view: .light) == .light)
        // The field's value never moves again.
        #expect(tracker.resolve(field: .light, view: .dark) == .dark)
        #expect(tracker.resolve(field: .light, view: .dark) == .dark)
        #expect(tracker.resolve(field: .light, view: .light) == .light)
        #expect(tracker.resolve(field: .light, view: .dark) == .dark)
    }

    @Test("An app that asks for dark keys gets them before the view catches up")
    func forcedDark() {
        var tracker = ThemeTracker()
        #expect(tracker.resolve(field: nil, view: .light) == .light)
        #expect(tracker.resolve(field: .dark, view: .light) == .dark)
        #expect(tracker.resolve(field: .dark, view: .light) == .dark)
        #expect(tracker.resolve(field: .dark, view: .dark) == .dark)
    }

    @Test("The first reading trusts the field over the view")
    func firstReading() {
        var tracker = ThemeTracker()
        #expect(tracker.resolve(field: .dark, view: .light) == .dark)
    }

    @Test("Opening again in another app starts from its own values")
    func reopened() {
        var tracker = ThemeTracker()
        _ = tracker.resolve(field: .dark, view: .dark)
        #expect(tracker.resolve(field: .dark, view: .light) == .light)
        #expect(tracker.resolve(field: nil, view: .light) == .light)
        #expect(tracker.resolve(field: .dark, view: .light) == .dark)
    }
}
