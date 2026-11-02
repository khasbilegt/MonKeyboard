import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct SuggestionPacingTests {
    /// Feed lists at `interval` for `duration` seconds; return the times a
    /// list would actually be shown (a pending show is cancelled by the next
    /// arrival, exactly as the view's timer is).
    private func shows(
        _ pacing: SuggestionPacing, every interval: TimeInterval, for duration: TimeInterval
    ) -> [TimeInterval] {
        var pacing = pacing
        var shown: [TimeInterval] = []
        var due: TimeInterval?
        var now: TimeInterval = 0
        while now < duration {
            if let d = due, d <= now { shown.append(d); due = nil; pacing.reset(shownAt: d) }
            due = now + pacing.delay(forListArrivingAt: now)
            now += interval
        }
        if let d = due { shown.append(d) }
        return shown
    }

    @Test func cursorWaitsUntilTheCaretRests() {
        // The caret steps every 0.1 s for 2 s: the bar holds, then shows once,
        // 0.3 s after the last step.
        let shown = shows(.cursor, every: 0.1, for: 2)
        #expect(shown.count == 1)
        #expect(abs(shown[0] - (1.9 + 0.3)) < 0.01 || abs(shown[0] - (2.0 + 0.3)) < 0.01, "\(shown)")
    }

    @Test func swipePreviewStaysLiveAtAReadablePace() {
        // Previews arrive every 40 ms (25/s) for 1.5 s of travel.
        let pacing = SuggestionPacing.swipe
        let cap = try! #require(pacing.maxWait)
        let shown = shows(pacing, every: 0.04, for: 1.5)
        // While previews keep coming, one change per cap — live, not 25/s.
        let during = shown.filter { $0 < 1.5 }
        #expect(during.count >= Int(1.5 / (cap + 0.04)) && during.count <= Int(1.5 / cap), "\(shown)")
        for (a, b) in zip(during, during.dropFirst()) {
            #expect(b - a >= cap - 0.01, "changes \(b - a) s apart")
        }
        // Once they stop, the last one lands after the settle wait.
        #expect(shown.last.map { $0 > 1.5 } == true)
    }

    @Test func swipeChangesNeverCutAMorphShort() {
        // MorphingLabel.duration (UIKit-only, so restated here).
        let morph: TimeInterval = 0.22
        let shown = shows(.swipe, every: 0.04, for: 1.5)
        for (a, b) in zip(shown, shown.dropFirst()) {
            #expect(b - a >= morph - 1e-9, "changes \(b - a) s apart")
        }
    }

    @Test func aPauseShowsAfterTheSettleWait() {
        var pacing = SuggestionPacing.swipe
        #expect(pacing.delay(forListArrivingAt: 0) == pacing.settle)
    }

    @Test func maxWaitCountsFromTheOldestWaitingList() {
        var pacing = SuggestionPacing(settle: 0.15, maxWait: 0.35)
        _ = pacing.delay(forListArrivingAt: 0)
        #expect(abs(pacing.delay(forListArrivingAt: 0.3) - 0.05) < 1e-9)
        #expect(pacing.delay(forListArrivingAt: 0.5) == 0)
        pacing.reset()
        #expect(pacing.delay(forListArrivingAt: 0.6) == 0.15)
    }
}
