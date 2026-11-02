import Foundation

/// What the keyboard has learned from this person's own typing: how often
/// they finish each word, and which word they finish after which. Never
/// leaves the device (persisted in `UserStore`'s learned tables).
///
/// Three uses:
/// - **Ranking.** A word they use often gets a bonus on top of its corpus
///   score, and more so right after the word they usually put before it.
/// - **Next word.** With nothing typed yet, the words they most often write
///   after the previous one come before the corpus's general successors.
/// - **New words.** A word outside the dictionary that they finished
///   `promotionCount` times — and kept, rather than letting it be corrected —
///   stops being treated as a typo.
///
/// Thread-safe: words are recorded on the main thread while suggestions are
/// computed on a background queue.
public final class PersonalModel: @unchecked Sendable {

    /// Finishing an unknown word this many times makes it a known word.
    public static let promotionCount = 3
    /// A successor needs this many sightings before it is offered as a next
    /// word — once is a coincidence.
    public static let successorMinimumCount = 2

    /// Ranking bonus in nats (the engine scores ln frequency): ln(1 + n),
    /// capped so habit can reorder close candidates but never turn a far
    /// correction into the autocorrect pick on its own.
    static let unigramBonusCap = 2.5
    static let bigramBonusCap = 2.5

    private let lock = NSLock()
    private var unigrams: [String: Int]
    private var bigrams: [String: [String: Int]]

    public init(unigrams: [(word: String, count: Int)] = [],
                bigrams: [(previous: String, word: String, count: Int)] = []) {
        var u: [String: Int] = [:]
        u.reserveCapacity(unigrams.count)
        for entry in unigrams { u[entry.word] = entry.count }
        var b: [String: [String: Int]] = [:]
        for entry in bigrams { b[entry.previous, default: [:]][entry.word] = entry.count }
        self.unigrams = u
        self.bigrams = b
    }

    /// Normalized form, or nil for what is not a word worth learning: digits,
    /// symbols, anything but letters and inner hyphens.
    public static func normalize(_ word: String) -> String? {
        let lower = word.lowercased()
        guard !lower.isEmpty, lower.count <= 32,
              lower.first?.isLetter == true, lower.last?.isLetter == true,
              lower.allSatisfy({ $0.isLetter || $0 == "-" }) else { return nil }
        return lower
    }

    /// One finished word, and the word finished right before it (nil at the
    /// start of a sentence or after the caret moved).
    public func record(_ word: String, after previous: String?) {
        guard let word = Self.normalize(word) else { return }
        let previous = previous.flatMap(Self.normalize)
        lock.lock()
        defer { lock.unlock() }
        unigrams[word, default: 0] += 1
        if let previous {
            bigrams[previous, default: [:]][word, default: 0] += 1
        }
    }

    /// Forget a word entirely (the user removed it).
    public func forget(_ word: String) {
        let word = word.lowercased()
        lock.lock()
        defer { lock.unlock() }
        unigrams[word] = nil
        bigrams[word] = nil
        for key in bigrams.keys { bigrams[key]?[word] = nil }
    }

    public func count(of word: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return unigrams[word.lowercased()] ?? 0
    }

    /// Score bonus (nats) for `candidate` coming after `previous`.
    public func bonus(for candidate: String, after previous: String?) -> Double {
        let word = candidate.lowercased()
        lock.lock()
        let unigram = unigrams[word] ?? 0
        let bigram = previous.map { bigrams[$0.lowercased()]?[word] ?? 0 } ?? 0
        lock.unlock()
        return min(log(1 + Double(unigram)), Self.unigramBonusCap)
            + min(log(1 + Double(bigram)), Self.bigramBonusCap)
    }

    /// The words most often finished after `previous`, most frequent first.
    public func successors(of previous: String, limit: Int) -> [String] {
        lock.lock()
        let followers = bigrams[previous.lowercased()] ?? [:]
        lock.unlock()
        return followers
            .filter { $0.value >= Self.successorMinimumCount }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map(\.key)
    }

    /// Words used at least `minimumCount` times, most used first.
    public func frequentWords(minimumCount: Int, limit: Int) -> [(word: String, count: Int)] {
        lock.lock()
        let snapshot = unigrams
        lock.unlock()
        return snapshot
            .filter { $0.value >= minimumCount }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .map { (word: $0.key, count: $0.value) }
    }
}
