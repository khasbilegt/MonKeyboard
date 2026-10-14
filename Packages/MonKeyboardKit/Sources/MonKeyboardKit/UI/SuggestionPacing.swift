import Foundation

/// How a gesture paces the suggestion bar while it steers the bar's content —
/// the space bar walking the caret over word after word, or a swipe whose
/// decoded word shifts every few points of travel. Showing each list as it
/// arrives flickers, so each new list restarts a `settle` wait and nothing
/// changes until the content holds still. `maxWait`, when set, caps how long
/// a list can be put off, so a live preview still moves at a readable pace.
///
/// Pure timing; `KeyboardView` owns the timer and the crossfade.
struct SuggestionPacing {
    var settle: TimeInterval
    var maxWait: TimeInterval?

    /// The caret runs over word after word: wait until it rests.
    static let cursor = SuggestionPacing(settle: 0.3, maxWait: nil)
    /// The swipe preview stays live, just not 25 changes a second. (0.15 s
    /// settle / 0.35 s cap, build 126, felt sluggish.)
    static let swipe = SuggestionPacing(settle: 0.06, maxWait: 0.15)

    /// When the oldest list still waiting arrived.
    private var waitingSince: TimeInterval?

    init(settle: TimeInterval, maxWait: TimeInterval?) {
        self.settle = settle
        self.maxWait = maxWait
    }

    /// A list arrived at `now`: how long to wait before showing it (or a
    /// later one that replaces it).
    mutating func delay(forListArrivingAt now: TimeInterval) -> TimeInterval {
        let since = waitingSince ?? now
        waitingSince = since
        guard let maxWait else { return settle }
        return min(settle, max(since + maxWait - now, 0))
    }

    /// The waiting list was shown or dropped; the next one starts afresh.
    mutating func reset() {
        waitingSince = nil
    }
}
