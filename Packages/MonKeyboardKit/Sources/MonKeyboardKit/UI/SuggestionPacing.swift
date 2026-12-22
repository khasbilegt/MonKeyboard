import Foundation

/// How a gesture paces the suggestion bar while it steers the bar's content —
/// the space bar walking the caret over word after word, or a swipe whose
/// decoded word shifts every few points of travel. Showing each list as it
/// arrives flickers, so each new list restarts a `settle` wait and nothing
/// changes until the content holds still. `maxWait`, when set, caps how long
/// a list can be put off, so a live preview still moves at a readable pace.
///
/// Pure timing; `KeyboardView` owns the timer, `MorphingLabel` the letter
/// morph each change plays.
struct SuggestionPacing {
    var settle: TimeInterval
    var maxWait: TimeInterval?
    /// No two changes closer than this, so each change's morph plays out.
    var minInterval: TimeInterval = 0

    /// The caret runs over word after word: wait until it rests.
    static let cursor = SuggestionPacing(settle: 0.3, maxWait: nil)
    /// The swipe preview stays live, just not 25 changes a second: at most
    /// ten. Letter morphs retarget mid-flight, so a change need not wait
    /// for the last one to finish — the system bar changes every 33–66 ms
    /// during a swipe. (0.15 s settle / 0.35 s cap, build 126, felt
    /// sluggish; build 142's 0.25 s cap waited out non-interruptible morphs.)
    static let swipe = SuggestionPacing(settle: 0.05, maxWait: 0.12, minInterval: 0.1)

    /// When the oldest list still waiting arrived.
    private var waitingSince: TimeInterval?
    /// When the bar last changed under this pacing.
    private var lastShown: TimeInterval?

    init(settle: TimeInterval, maxWait: TimeInterval?, minInterval: TimeInterval = 0) {
        self.settle = settle
        self.maxWait = maxWait
        self.minInterval = minInterval
    }

    /// A list arrived at `now`: how long to wait before showing it (or a
    /// later one that replaces it).
    mutating func delay(forListArrivingAt now: TimeInterval) -> TimeInterval {
        let since = waitingSince ?? now
        waitingSince = since
        var delay = settle
        if let maxWait { delay = min(settle, max(since + maxWait - now, 0)) }
        if let lastShown { delay = max(delay, lastShown + minInterval - now) }
        return delay
    }

    /// The waiting list was shown (at `shownAt`) or dropped (nil); the next
    /// one starts afresh.
    mutating func reset(shownAt: TimeInterval? = nil) {
        waitingSince = nil
        if let shownAt { lastShown = shownAt }
    }
}
