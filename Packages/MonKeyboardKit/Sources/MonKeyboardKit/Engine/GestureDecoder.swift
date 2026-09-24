import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One finger path across the key grid, in keyboard-view coordinates.
///
/// The key centres travel with the stroke rather than being rebuilt by the
/// decoder: they come from the laid-out key views the finger actually crossed,
/// so decoding can never disagree with what was on screen (landscape, iPad and
/// Split View all change the geometry).
public struct GestureStroke: Sendable {
    public let points: [CGPoint]
    /// Seconds since the touch began, one per point. Empty when the source
    /// did not record timing (synthetic strokes). The decoder ignores it; it
    /// is kept for recordings, where velocity is evidence a later decoder
    /// can use and a replay cannot recover otherwise.
    public let timestamps: [TimeInterval]
    public let keyCenters: [Character: CGPoint]
    public let keyWidth: CGFloat
    public let keyHeight: CGFloat

    public init(points: [CGPoint],
                timestamps: [TimeInterval] = [],
                keyCenters: [Character: CGPoint],
                keyWidth: CGFloat,
                keyHeight: CGFloat) {
        self.points = points
        self.timestamps = timestamps.count == points.count ? timestamps : []
        self.keyCenters = keyCenters
        self.keyWidth = keyWidth
        self.keyHeight = keyHeight
    }

    /// Whether `word` could plausibly be what this stroke meant: its first and
    /// last letters have keys within `tolerance` key widths of where the finger
    /// landed and lifted. A weak-label sanity check, not a decoder — a user who
    /// swipes one word, deletes it and types an unrelated one has changed their
    /// mind, and that pair must not be recorded as a decoder miss.
    public func plausiblyEncodes(_ word: String, tolerance: CGFloat = 2.0) -> Bool {
        guard let first = points.first, let last = points.last, keyWidth > 0 else { return false }
        let letters = GestureDecoder.collapse(word)
        guard let head = letters.first, let tail = letters.last,
              let headCentre = keyCenters[head], let tailCentre = keyCenters[tail] else { return false }
        let limit = tolerance * keyWidth
        return first.distance(to: headCentre) <= limit && last.distance(to: tailCentre) <= limit
    }

    /// Total path length in points.
    public var length: CGFloat {
        guard points.count > 1 else { return 0 }
        return zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat {
        (self - other).magnitude
    }

    static func - (a: CGPoint, b: CGPoint) -> CGPoint {
        CGPoint(x: a.x - b.x, y: a.y - b.y)
    }

    var magnitude: CGFloat { (x * x + y * y).squareRoot() }
}

public struct GestureCandidate: Sendable, Equatable {
    public let word: String
    public let score: Double
}

/// SHARK2-style word-gesture decoder (Kristensson & Zhai, UIST 2004).
///
/// A word's template is its *ideal trace*: the polyline through the key centres
/// of its letters. Both the stroke and each template are resampled to
/// `sampleCount` equidistant points and compared on two channels — location
/// (absolute position) and shape (centroid- and scale-normalised) — combined
/// linearly with a log-frequency prior.
///
/// The linear form is deliberate. Kristensson also gives a Gaussian
/// per-channel formulation, but the linear weighted sum (dissertation Eq. 4.20)
/// is easier to tune and, being in one measurement space, blends additively
/// with a log-probability language-model term when that lands. Starting weights
/// are FUTO's Optuna-tuned SHARK2 baseline: location carries ~3x shape.
///
/// Repeated letters are deliberately NOT distinguished: a doubled letter adds a
/// zero-length segment, so бол and боол have byte-identical templates. Measured
/// on our layout, that class is 4.8% of the 40K vocabulary and no geometric
/// channel can separate it — frequency (and later the trigram) decides, which
/// is why templates collapse consecutive duplicates and the ranking leans on
/// the frequency prior.
public struct GestureDecoder: Sendable {

    /// Matches the 40 points validated in the CHI 2015 clarity work (96.9%
    /// nearest-neighbour agreement against 100 points); CHI 2025 uses 32.
    public static let sampleCount = 40

    private let words: [String]
    private let logFrequency: [Double]
    /// Collapsed key sequence per word, as letter ids rather than Characters.
    /// The hot loop touches these once per candidate per letter, and hashing
    /// Characters there dominated the decode; ids index a flat array instead.
    private let keySequences: [[Int]]
    /// Letter → id, assigned once over the vocabulary's alphabet.
    private let letterIds: [Character: Int]
    /// (first letter id, last letter id) → word indices.
    private let buckets: [Pair: [Int]]

    struct Pair: Hashable { let first: Int; let last: Int }

    /// The linear score's coefficients. Injectable so the replay bench can
    /// grid-search them over recorded strokes; the defaults are what ships.
    public struct Weights: Sendable, Equatable {
        public var shape: Double
        public var location: Double
        /// Multiplies ln(corpus frequency). Note the scale: a 60x frequency
        /// gap (ахад 1.7K vs ахмад 105K) is ln 60 ≈ 4.1, i.e. 1.6 points of
        /// score at 0.40 — more than a whole extra key's detour costs on the
        /// location channel. Where that is wrong is exactly what recordings
        /// are for.
        public var frequency: Double
        /// How much the *endpoints* count, over and above their share of the
        /// averaged location distance.
        ///
        /// Mongolian needs this. Case and possessive endings differ only at
        /// the tail of the path, so the averaged channels barely separate
        /// them while the frequency prior separates them decisively in the
        /// wrong direction: хүүг (62K) traced precisely from х to г still lost
        /// to хүн (2.09M), because ending one key away cost only ~0.37 while
        /// хүн's frequency edge was ~1.41. Charging the first and last points
        /// directly restores the evidence a deliberate start and finish
        /// carries. Kristensson's linear formulation makes exactly this
        /// per-point emphasis explicit (dissertation Eq. 4.21-4.22).
        public var endpoint: Double
        /// Letter coverage: charge a candidate for each of its letters whose
        /// key the finger never came within half a key of, in key widths of
        /// shortfall. "It gave me a letter I never swiped over." Zero = off.
        public var coverage: Double
        /// Turn matching: charge |sharp turns in the stroke − sharp turns in
        /// the template|. A same-row reversal (ахад) is a U-turn the flat
        /// alternative (ард) does not have, and the averaged channels barely
        /// see it. Zero = off.
        public var turns: Double
        /// Loop-tolerant reversals: bulge the template at a same-row reversal
        /// by this many key heights, downward, because a finger loops rather
        /// than retraces. Zero = the ideal zero-area reversal.
        public var loopBulge: Double

        public init(shape: Double = 1.0, location: Double = 2.99,
                    frequency: Double = 0.15, endpoint: Double = 1.6,
                    coverage: Double = 1.0, turns: Double = 0, loopBulge: Double = 0.25) {
            self.shape = shape
            self.location = location
            self.frequency = frequency
            self.endpoint = endpoint
            self.coverage = coverage
            self.turns = turns
            self.loopBulge = loopBulge
        }

        /// Shape and location are FUTO's Optuna-tuned SHARK2 baseline; the
        /// endpoint term was tuned on owner reports. Frequency, coverage and
        /// loop bulge were set on synthetic strokes (`swipe-bench synth`,
        /// 2026-09-24): frequency 0.40 → 0.15 alone lifted synthetic top-1
        /// from 86% to 93% and held across a noise sweep; coverage 1.0 and
        /// bulge 0.25 added about one point each. The turn term did not earn
        /// its place there (it trades эхэд for эхэнд). All of this is
        /// provisional until real recordings replay through the bench —
        /// see docs/SWIPE.md.
        public static let `default` = Weights()
    }

    public let weights: Weights
    /// Every word in the vocabulary, for "could this label have been decoded
    /// at all" — a miss on an out-of-vocabulary word is a vocabulary problem,
    /// not a scoring one, and the replay report keeps them apart.
    private let wordSet: Set<String>

    /// A candidate's endpoints must lie within this many key widths of the
    /// stroke's endpoints. Treated as a heuristic, not a lossless filter: the
    /// claim that endpoint pruning is lossless does not hold up, so a miss
    /// retries at `fallbackEndpointRadius`.
    private let endpointRadius: CGFloat = 1.9
    private let fallbackEndpointRadius: CGFloat = 3.2

    public init(entries: [(word: String, frequency: Int)], weights: Weights = .default) {
        self.weights = weights
        var words: [String] = []
        var logs: [Double] = []
        var sequences: [[Int]] = []
        var buckets: [Pair: [Int]] = [:]
        var letterIds: [Character: Int] = [:]
        words.reserveCapacity(entries.count)
        for (word, frequency) in entries {
            let collapsed = Self.collapse(word)
            guard collapsed.count >= 2 else { continue }
            let ids = collapsed.map { letter -> Int in
                if let id = letterIds[letter] { return id }
                let id = letterIds.count
                letterIds[letter] = id
                return id
            }
            buckets[Pair(first: ids[0], last: ids[ids.count - 1]), default: []]
                .append(words.count)
            words.append(word)
            logs.append(log(Double(max(frequency, 1))))
            sequences.append(ids)
        }
        self.words = words
        self.wordSet = Set(words)
        self.logFrequency = logs
        self.keySequences = sequences
        self.letterIds = letterIds
        self.buckets = buckets
    }

    /// Whether the decoder could ever produce `word`.
    public func contains(_ word: String) -> Bool {
        wordSet.contains(word.lowercased())
    }

    /// Consecutive duplicates removed: a repeated letter cannot bend the path.
    public static func collapse(_ word: String) -> [Character] {
        var out: [Character] = []
        for character in word.lowercased() where out.last != character {
            out.append(character)
        }
        return out
    }

    public var vocabularyCount: Int { words.count }

    // MARK: - Decoding

    public func decode(_ stroke: GestureStroke, limit: Int = 3) -> [GestureCandidate] {
        guard stroke.points.count >= 2, stroke.keyWidth > 0 else { return [] }
        let sampled = Self.resample(stroke.points, count: Self.sampleCount)
        guard sampled.count == Self.sampleCount else { return [] }
        let normalized = Self.normalizeShape(sampled)
        // Length is measured on the RESAMPLED polyline, not the raw one. Raw
        // touch input wiggles, and arc length counts every wiggle: a jittery
        // trace can measure several times its true span, which made the length
        // gate below reject every candidate. Equidistant samples are far enough
        // apart that the chords between them cut across the noise.
        let strokeLength = Self.pathLength(sampled)
        let strokeTurns = weights.turns > 0 ? Self.sharpTurns(sampled) : 0

        // Letter ids indexed into a flat array: every candidate looks up every
        // one of its letters, and hashing Characters there was the decode's
        // dominant cost.
        var centers = [CGPoint?](repeating: nil, count: letterIds.count)
        for (letter, id) in letterIds {
            centers[id] = stroke.keyCenters[letter]
        }

        var results = score(stroke: stroke, centers: centers, sampled: sampled,
                            normalized: normalized, strokeLength: strokeLength,
                            strokeTurns: strokeTurns, radius: endpointRadius, limit: limit)
        if results.isEmpty {
            results = score(stroke: stroke, centers: centers, sampled: sampled,
                            normalized: normalized, strokeLength: strokeLength,
                            strokeTurns: strokeTurns, radius: fallbackEndpointRadius, limit: limit)
        }
        return results
    }

    private func score(stroke: GestureStroke,
                       centers: [CGPoint?],
                       sampled: [CGPoint],
                       normalized: [CGPoint],
                       strokeLength: CGFloat,
                       strokeTurns: Int,
                       radius: CGFloat,
                       limit: Int) -> [GestureCandidate] {
        let tolerance = radius * stroke.keyWidth
        let starts = letterIds(near: sampled[0], centers: centers, within: tolerance)
        let ends = letterIds(near: sampled[sampled.count - 1], centers: centers,
                             within: tolerance)
        guard !starts.isEmpty, !ends.isEmpty else { return [] }

        var best: [GestureCandidate] = []
        for first in starts {
            for last in ends {
                guard let indices = buckets[Pair(first: first, last: last)] else { continue }
                for index in indices {
                    guard let candidate = evaluate(
                        index: index, stroke: stroke, centers: centers, sampled: sampled,
                        normalized: normalized, strokeLength: strokeLength, strokeTurns: strokeTurns
                    ) else { continue }
                    best.append(candidate)
                }
            }
        }
        return Array(best.sorted { $0.score > $1.score }.prefix(limit))
    }

    private func evaluate(index: Int,
                          stroke: GestureStroke,
                          centers: [CGPoint?],
                          sampled: [CGPoint],
                          normalized: [CGPoint],
                          strokeLength: CGFloat,
                          strokeTurns: Int) -> GestureCandidate? {
        // Length gate FIRST, computed without building anything: a three-letter
        // path cannot explain a long sweep. This is the only cheap rejection
        // available, and it has to come before the allocations below — scoring
        // every candidate in the endpoint buckets allocates four arrays each
        // and cost 65 ms per stroke before this gate was hoisted.
        guard let templateLength = templateLength(index, centers: centers) else { return nil }
        if strokeLength > 0, templateLength > 0 {
            let ratio = templateLength / strokeLength
            guard ratio > 0.4, ratio < 2.5 else { return nil }
        }
        guard var template = trace(index, centers: centers) else { return nil }
        if weights.loopBulge > 0 {
            template = Self.bulgeReversals(template, by: weights.loopBulge * stroke.keyHeight)
        }
        let resampled = Self.resample(template, count: Self.sampleCount)
        guard resampled.count == Self.sampleCount else { return nil }

        var location: CGFloat = 0
        for i in 0..<Self.sampleCount {
            location += sampled[i].distance(to: resampled[i])
        }
        location /= CGFloat(Self.sampleCount) * stroke.keyWidth

        let templateShape = Self.normalizeShape(resampled)
        var shape: CGFloat = 0
        for i in 0..<Self.sampleCount {
            shape += normalized[i].distance(to: templateShape[i])
        }
        shape /= CGFloat(Self.sampleCount)

        // Endpoint fit, measured against this candidate's own first and last
        // keys. Jitter at the ends affects every candidate alike, so what
        // survives is the real difference — a word ending one key over pays for
        // it instead of buying its way past on frequency.
        let sequence = keySequences[index]
        var endpoints: CGFloat = 0
        if let head = centers[sequence[0]], let tail = centers[sequence[sequence.count - 1]] {
            endpoints = (sampled[0].distance(to: head)
                         + sampled[Self.sampleCount - 1].distance(to: tail))
                / stroke.keyWidth
        }

        var coverage: CGFloat = 0
        if weights.coverage > 0 {
            // Nearest approach of the stroke to each of the word's keys, less
            // half a key: passing anywhere over the key is free.
            let free = stroke.keyWidth / 2
            for point in template {
                var nearest = CGFloat.greatestFiniteMagnitude
                for sample in sampled {
                    let d = point.distance(to: sample)
                    if d < nearest { nearest = d }
                }
                coverage += max(0, nearest - free) / stroke.keyWidth
            }
        }

        var turnMismatch = 0
        if weights.turns > 0 {
            turnMismatch = abs(strokeTurns - Self.sharpTurns(resampled))
        }

        let score = weights.frequency * logFrequency[index]
            - weights.location * Double(location)
            - weights.shape * Double(shape)
            - weights.endpoint * Double(endpoints)
            - weights.coverage * Double(coverage)
            - weights.turns * Double(turnMismatch)
        return GestureCandidate(word: words[index], score: score)
    }

    /// The score of one specific word for a stroke, term by term — for the
    /// bench's miss diagnosis ("which channel sank the right word?"). Nil if
    /// the word is not in the vocabulary or cannot be traced on this layout.
    /// Bypasses the endpoint prefilter and the length gate on purpose, and
    /// reports whether each would have dropped the word.
    public struct Explanation: Sendable {
        public var word: String
        public var location: Double
        public var shape: Double
        public var endpoints: Double
        public var logFrequency: Double
        public var lengthRatio: Double
        public var score: Double
        public var passesEndpointFilter: Bool
        public var passesLengthGate: Bool
    }

    public func explain(_ word: String, for stroke: GestureStroke) -> Explanation? {
        guard let index = words.firstIndex(of: word.lowercased()) else { return nil }
        guard stroke.points.count >= 2, stroke.keyWidth > 0 else { return nil }
        let sampled = Self.resample(stroke.points, count: Self.sampleCount)
        guard sampled.count == Self.sampleCount else { return nil }
        let normalized = Self.normalizeShape(sampled)
        let strokeLength = Self.pathLength(sampled)
        var centers = [CGPoint?](repeating: nil, count: letterIds.count)
        for (letter, id) in letterIds { centers[id] = stroke.keyCenters[letter] }
        guard let template = trace(index, centers: centers),
              let templateLength = templateLength(index, centers: centers) else { return nil }
        let resampled = Self.resample(template, count: Self.sampleCount)
        var location: CGFloat = 0
        for i in 0..<Self.sampleCount { location += sampled[i].distance(to: resampled[i]) }
        location /= CGFloat(Self.sampleCount) * stroke.keyWidth
        let templateShape = Self.normalizeShape(resampled)
        var shape: CGFloat = 0
        for i in 0..<Self.sampleCount { shape += normalized[i].distance(to: templateShape[i]) }
        shape /= CGFloat(Self.sampleCount)
        let sequence = keySequences[index]
        var endpoints: CGFloat = 0
        if let head = centers[sequence[0]], let tail = centers[sequence[sequence.count - 1]] {
            endpoints = (sampled[0].distance(to: head) + sampled[Self.sampleCount - 1].distance(to: tail)) / stroke.keyWidth
        }
        let ratio = strokeLength > 0 ? templateLength / strokeLength : 0
        let tolerance = endpointRadius * stroke.keyWidth
        let passesEndpoints = centers[sequence[0]].map { sampled[0].distance(to: $0) <= tolerance } ?? false
            && centers[sequence[sequence.count - 1]].map { sampled[Self.sampleCount - 1].distance(to: $0) <= tolerance } ?? false
        let score = weights.frequency * logFrequency[index]
            - weights.location * Double(location)
            - weights.shape * Double(shape)
            - weights.endpoint * Double(endpoints)
        return Explanation(word: words[index], location: Double(location), shape: Double(shape),
                           endpoints: Double(endpoints), logFrequency: logFrequency[index],
                           lengthRatio: Double(ratio), score: score,
                           passesEndpointFilter: passesEndpoints,
                           passesLengthGate: ratio > 0.4 && ratio < 2.5)
    }

    /// Ids of letters whose key centre sits within `tolerance` of `point`.
    private func letterIds(near point: CGPoint,
                           centers: [CGPoint?],
                           within tolerance: CGFloat) -> [Int] {
        var ids: [Int] = []
        for (id, centre) in centers.enumerated() {
            guard let centre, point.distance(to: centre) <= tolerance else { continue }
            ids.append(id)
        }
        return ids
    }

    /// Ideal-trace length without materialising the trace — the hot path's
    /// rejection test, so it must not allocate. Nil when a letter has no
    /// base-layer key.
    private func templateLength(_ index: Int, centers: [CGPoint?]) -> CGFloat? {
        let sequence = keySequences[index]
        guard let firstId = sequence.first, let start = centers[firstId] else { return nil }
        var previous = start
        var total: CGFloat = 0
        for id in sequence.dropFirst() {
            guard let centre = centers[id] else { return nil }
            total += previous.distance(to: centre)
            previous = centre
        }
        return total
    }

    /// A word's ideal trace: the polyline through its letters' key centres.
    /// Nil when the word uses a letter with no base-layer key (щ, ъ are
    /// long-press only, so they cannot be swiped at all).
    private func trace(_ index: Int, centers: [CGPoint?]) -> [CGPoint]? {
        let sequence = keySequences[index]
        var points: [CGPoint] = []
        points.reserveCapacity(sequence.count)
        for id in sequence {
            guard let centre = centers[id] else { return nil }
            points.append(centre)
        }
        return points.count >= 2 ? points : nil
    }

    // MARK: - Geometry

    /// Sharp direction changes along a resampled polyline. Direction is taken
    /// over a window of `window` samples either side so a loop several
    /// samples wide still reads as one turn, and jitter between neighbours
    /// does not. A turn is counted where the heading changes by more than
    /// 120°, and consecutive counted samples collapse into one turn.
    static func sharpTurns(_ points: [CGPoint], window: Int = 3) -> Int {
        guard points.count > 2 * window + 1 else { return 0 }
        var turns = 0
        var inTurn = false
        for i in window..<(points.count - window) {
            let before = points[i] - points[i - window]
            let after = points[i + window] - points[i]
            let lb = before.magnitude, la = after.magnitude
            guard lb > 0, la > 0 else { continue }
            let cosine = (before.x * after.x + before.y * after.y) / (lb * la)
            let sharp = cosine < -0.5 // > 120°
            if sharp, !inTurn { turns += 1 }
            inTurn = sharp
        }
        return turns
    }

    /// Where a template retraces along a row (a→х→а), a finger loops instead.
    /// Insert a vertex `bulge` below the reversal point so the ideal trace
    /// has the loop's extent; the reversal vertex itself stays, so the path
    /// still passes over the key.
    static func bulgeReversals(_ points: [CGPoint], by bulge: CGFloat) -> [CGPoint] {
        guard points.count >= 3, bulge > 0 else { return points }
        var out: [CGPoint] = [points[0]]
        for i in 1..<(points.count - 1) {
            let a = points[i - 1], b = points[i], c = points[i + 1]
            let sameRow = abs(a.y - b.y) < 1 && abs(b.y - c.y) < 1
            let turnsBack = (b.x - a.x) * (c.x - b.x) < 0
            if sameRow, turnsBack {
                // Half-way out, the loop's bottom, half-way back.
                let dx = (b.x - a.x) * 0.5
                out.append(CGPoint(x: b.x - dx * 0.4, y: b.y + bulge * 0.7))
                out.append(CGPoint(x: b.x, y: b.y + bulge))
                out.append(CGPoint(x: b.x - dx * 0.4, y: b.y + bulge * 0.7))
            } else {
                out.append(b)
            }
        }
        out.append(points[points.count - 1])
        return out
    }

    static func pathLength(_ points: [CGPoint]) -> CGFloat {
        guard points.count > 1 else { return 0 }
        return zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    /// Arc-length equidistant resampling to a fixed point count.
    static func resample(_ points: [CGPoint], count: Int) -> [CGPoint] {
        guard count > 1, let first = points.first else { return [] }
        guard points.count > 1 else { return Array(repeating: first, count: count) }

        var cumulative: [CGFloat] = [0]
        cumulative.reserveCapacity(points.count)
        for (a, b) in zip(points, points.dropFirst()) {
            cumulative.append(cumulative[cumulative.count - 1] + a.distance(to: b))
        }
        let total = cumulative[cumulative.count - 1]
        guard total > 0 else { return Array(repeating: first, count: count) }

        var out: [CGPoint] = []
        out.reserveCapacity(count)
        var segment = 0
        for i in 0..<count {
            let target = total * CGFloat(i) / CGFloat(count - 1)
            while segment < points.count - 2, cumulative[segment + 1] < target {
                segment += 1
            }
            let span = cumulative[segment + 1] - cumulative[segment]
            let t = span > 0 ? (target - cumulative[segment]) / span : 0
            let a = points[segment], b = points[segment + 1]
            out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return out
    }

    /// Synthetic frequency for personal words, matching what the correction
    /// engine gives them: reachable by a gesture without outranking real
    /// high-frequency vocabulary.
    public static let userWordFrequency = 40_000

    /// The bundled top-frequency slice (`swipe-words.tsv`, 40K words), parsed
    /// once. Parsing is the expensive part (~190 ms), so it is cached and the
    /// index is rebuilt cheaply when personal words change.
    public static func bundledEntries() -> [(word: String, frequency: Int)]? {
        cacheLock.lock()
        let cached = cachedBundledEntries
        cacheLock.unlock()
        if let cached { return cached }
        guard let url = Bundle.module.url(forResource: "swipe-words", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var entries: [(word: String, frequency: Int)] = []
        entries.reserveCapacity(40_000)
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "\t")
            guard parts.count == 2, let frequency = Int(parts[1]) else { continue }
            entries.append((String(parts[0]), frequency))
        }
        guard !entries.isEmpty else { return nil }
        cacheLock.lock()
        cachedBundledEntries = entries
        cacheLock.unlock()
        return entries
    }

    // Synchronization.Mutex would need macOS 15; this package supports 14.
    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cachedBundledEntries:
        [(word: String, frequency: Int)]?

    /// Nil if the resource is missing, in which case swipe stays unavailable
    /// rather than decoding against nothing.
    ///
    /// `extraWords` are the user's personal words, folded in so a word they
    /// just taught the keyboard is swipeable immediately; `excluding` drops
    /// words they banished, so a removed typo cannot come back via a gesture.
    public static func bundled(extraWords: [String] = [],
                               excluding: Set<String> = [],
                               weights: Weights = .default) -> GestureDecoder? {
        guard let base = bundledEntries() else { return nil }
        var entries = excluding.isEmpty
            ? base
            : base.filter { !excluding.contains($0.word) }
        for word in extraWords where !excluding.contains(word) {
            entries.append((word, userWordFrequency))
        }
        return GestureDecoder(entries: entries, weights: weights)
    }

    /// Shape channel: centroid to the origin, longer bounding-box side to 1.
    static func normalizeShape(_ points: [CGPoint]) -> [CGPoint] {
        guard !points.isEmpty else { return [] }
        let n = CGFloat(points.count)
        let cx = points.reduce(0) { $0 + $1.x } / n
        let cy = points.reduce(0) { $0 + $1.y } / n
        var minX = CGFloat.greatestFiniteMagnitude, maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let span = max(maxX - minX, maxY - minY)
        guard span > 0 else {
            return Array(repeating: .zero, count: points.count)
        }
        return points.map { CGPoint(x: ($0.x - cx) / span, y: ($0.y - cy) / span) }
    }
}
