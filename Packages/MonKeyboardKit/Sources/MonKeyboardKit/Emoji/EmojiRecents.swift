import Foundation

/// Recently used emoji, ranked by frecency: every use adds one, and all scores
/// decay a little with each use, so a burst of an emoji today outranks one
/// used often long ago — the system keyboard's "frequently used" feel.
///
/// Stored as a plain dictionary in user defaults. The keyboard passes its own
/// defaults when the App Group is unreachable (no Full Access), so recents
/// work either way; the app's "clear" can only reach the shared copy.
public final class EmojiRecents {

    /// How many the panel shows, as on iOS.
    public static let shownCount = 30
    /// Kept beyond the shown ones so an emoji pushed off the list keeps its
    /// history if it comes back.
    static let storedCount = 60
    /// Applied to every score on each use.
    static let decay = 0.95

    public static let defaultsKey = "emoji.recents"

    private let defaults: UserDefaults
    private var scores: [String: Double]

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        scores = defaults.dictionary(forKey: Self.defaultsKey) as? [String: Double] ?? [:]
    }

    /// Best first. Empty until something has been used.
    public var ranked: [String] {
        Array(scores.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key).prefix(Self.shownCount))
    }

    /// What the recents section shows: the user's, or Apple's starter set
    /// before there are any.
    public func shown(fallback: [String]) -> [String] {
        let list = ranked
        return list.isEmpty ? Array(fallback.prefix(Self.shownCount)) : list
    }

    public func record(_ emoji: String) {
        for key in scores.keys { scores[key]! *= Self.decay }
        scores[emoji, default: 0] += 1
        if scores.count > Self.storedCount {
            let keep = scores.sorted { $0.value > $1.value }.prefix(Self.storedCount)
            scores = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        defaults.set(scores, forKey: Self.defaultsKey)
    }

    public func clear() {
        scores = [:]
        defaults.removeObject(forKey: Self.defaultsKey)
    }

    /// Clear from outside the keyboard (the app's Settings).
    public static func clear(in defaults: UserDefaults?) {
        defaults?.removeObject(forKey: defaultsKey)
    }
}
