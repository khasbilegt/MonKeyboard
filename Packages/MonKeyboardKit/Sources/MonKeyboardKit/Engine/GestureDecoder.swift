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
    /// ln(corpus frequency) as the decoder scored it, carried along so the
    /// context rerank can swap it out without searching the vocabulary for
    /// the word again. Nil for candidates that did not come from a decoder.
    public let logFrequency: Double?

    public init(word: String, score: Double, logFrequency: Double? = nil) {
        self.word = word
        self.score = score
        self.logFrequency = logFrequency
    }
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
    /// Packed: word i's ids are `letters[sequenceStarts[i]..<sequenceStarts[i+1]]`
    /// (40K separate [Int] arrays cost ~3 MB of keyboard memory).
    private let letters: [UInt8]
    private let sequenceStarts: [UInt32]
    /// Letter → id, assigned once over the vocabulary's alphabet.
    private let letterIds: [Character: Int]
    /// (first letter id, last letter id) → word indices.
    private let buckets: [Pair: [UInt32]]

    struct Pair: Hashable { let first: Int; let last: Int }

    /// The linear score's coefficients. Injectable so the replay bench can
    /// grid-search them over recorded strokes; the defaults are what ships.
    public struct Weights: Sendable, Equatable {
        public var shape: Double
        public var location: Double
        /// Multiplies ln(corpus frequency). Judge it only against the other
        /// weights: they are fitted together, so what matters is the ratio.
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
        /// The location distance again, under dynamic time warping, which
        /// lets a stroke that lingers or hurries along part of the path still
        /// match the template point for point. As a replacement for the
        /// index-aligned channel it gained nothing; beside it, it does.
        /// Computed only for the shortlist (`refineDepth`). Zero = off.
        public var warped: Double
        /// In-order key visits (`visits(_:)`). Zero = off.
        public var visits: Double
        /// Mismatch between the template's length and the stroke's. Zero = off.
        public var length: Double

        public init(shape: Double = 3.0, location: Double = 2.85,
                    frequency: Double = 0.92, endpoint: Double = 1.15,
                    coverage: Double = 0, turns: Double = 0, loopBulge: Double = 0.25,
                    warped: Double = 4.35, visits: Double = 0.57, length: Double = 2.9) {
            self.shape = shape
            self.location = location
            self.frequency = frequency
            self.endpoint = endpoint
            self.coverage = coverage
            self.turns = turns
            self.loopBulge = loopBulge
            self.warped = warped
            self.visits = visits
            self.length = length
        }

        /// Fitted on the owner's 1,990 recorded strokes (2026-12-22,
        /// `swipe-bench fit`): a softmax over each stroke's shortlist, so a
        /// score difference reads as log-odds. Simulating live typing on
        /// sentences the fit never saw, 79.5% → 84.1% top-1 against the
        /// September weights. In-order visits and the length term made
        /// coverage and turn matching redundant (both now 0). docs/SWIPE.md
        /// has the table; never replace these with a synthetic fit.
        public static let `default` = Weights()
    }

    public let weights: Weights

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
        var letters: [UInt8] = []
        var starts: [UInt32] = [0]
        var buckets: [Pair: [UInt32]] = [:]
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
            // Letter ids are packed as bytes; a vocabulary with more than 256
            // distinct letters (only possible via odd personal words) skips
            // the words past that point rather than overflow.
            guard ids.allSatisfy({ $0 < 256 }) else { continue }
            buckets[Pair(first: ids[0], last: ids[ids.count - 1]), default: []]
                .append(UInt32(words.count))
            words.append(word)
            logs.append(log(Double(max(frequency, 1))))
            letters.append(contentsOf: ids.map { UInt8($0) })
            starts.append(UInt32(letters.count))
        }
        self.words = words
        self.logFrequency = logs
        self.letters = letters
        self.sequenceStarts = starts
        self.letterIds = letterIds
        self.buckets = buckets
    }

    /// Whether the decoder could ever produce `word` — for the replay
    /// report, which keeps out-of-vocabulary misses apart from scoring ones.
    /// A linear scan: the keyboard never asks, and a set of 40K words would
    /// sit in its memory for nothing.
    public func contains(_ word: String) -> Bool {
        words.contains(word.lowercased())
    }

    /// Word `index`'s letter ids.
    private func sequence(_ index: Int) -> ArraySlice<UInt8> {
        letters[Int(sequenceStarts[index])..<Int(sequenceStarts[index + 1])]
    }

    /// ln(corpus frequency) as the score uses it; nil if not in the vocabulary.
    public func logFrequency(of word: String) -> Double? {
        words.firstIndex(of: word.lowercased()).map { logFrequency[$0] }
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
        decode(stroke, limit: limit, observe: nil)
    }

    private func decode(_ stroke: GestureStroke, limit: Int,
                        observe: ((GestureCandidate, Terms) -> Void)?) -> [GestureCandidate] {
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
        let strokeTurns = weights.turns > 0 || observe != nil ? Self.sharpTurns(sampled) : 0

        // Letter ids indexed into a flat array: every candidate looks up every
        // one of its letters, and hashing Characters there was the decode's
        // dominant cost.
        var centers = [CGPoint?](repeating: nil, count: letterIds.count)
        for (letter, id) in letterIds {
            centers[id] = stroke.keyCenters[letter]
        }
        let keyCosts = weights.visits > 0 || observe != nil
            ? Self.keyCosts(centers: centers, sampled: sampled, keyWidth: stroke.keyWidth) : []

        var results = score(stroke: stroke, centers: centers, sampled: sampled,
                            normalized: normalized, strokeLength: strokeLength,
                            strokeTurns: strokeTurns, keyCosts: keyCosts, radius: endpointRadius, limit: limit, observe: observe)
        if results.isEmpty {
            results = score(stroke: stroke, centers: centers, sampled: sampled,
                            normalized: normalized, strokeLength: strokeLength,
                            strokeTurns: strokeTurns, keyCosts: keyCosts, radius: fallbackEndpointRadius, limit: limit, observe: observe)
        }
        return results
    }

    private func score(stroke: GestureStroke,
                       centers: [CGPoint?],
                       sampled: [CGPoint],
                       normalized: [CGPoint],
                       strokeLength: CGFloat,
                       strokeTurns: Int,
                       keyCosts: [CGFloat],
                       radius: CGFloat,
                       limit: Int,
                       observe: ((GestureCandidate, Terms) -> Void)?) -> [GestureCandidate] {
        let tolerance = radius * stroke.keyWidth
        let starts = letterIds(near: sampled[0], centers: centers, within: tolerance)
        let ends = letterIds(near: sampled[sampled.count - 1], centers: centers,
                             within: tolerance)
        guard !starts.isEmpty, !ends.isEmpty else { return [] }

        var scored: [(index: Int, terms: Terms, score: Double)] = []
        for first in starts {
            for last in ends {
                guard let indices = buckets[Pair(first: first, last: last)] else { continue }
                for index in indices {
                    guard let terms = evaluate(
                        index: Int(index), stroke: stroke, centers: centers, sampled: sampled,
                        normalized: normalized, strokeLength: strokeLength, strokeTurns: strokeTurns,
                        keyCosts: keyCosts, allTerms: observe != nil
                    ) else { continue }
                    scored.append((Int(index), terms, score(terms)))
                }
            }
        }
        scored.sort { $0.score > $1.score }
        if weights.warped > 0 || observe != nil {
            // Second pass: the alignment costs more than every other term
            // together, so only words still in the running pay for it.
            scored.removeLast(max(0, scored.count - max(Self.refineDepth, limit)))
            for i in scored.indices {
                guard let template = template(scored[i].index, centers: centers, stroke: stroke) else { continue }
                scored[i].terms.warped = Double(Self.warpedDistance(sampled, template.resampled)
                                                / (CGFloat(Self.sampleCount) * stroke.keyWidth))
                scored[i].score = score(scored[i].terms)
            }
            scored.sort { $0.score > $1.score }
        }
        return scored.prefix(limit).map { entry in
            let candidate = GestureCandidate(word: words[entry.index], score: entry.score,
                                             logFrequency: entry.terms.logFrequency)
            observe?(candidate, entry.terms)
            return candidate
        }
    }

    /// How many first-pass candidates get the warped alignment. The recorded
    /// labels sit within the first pass's top 60 for 95.5% of strokes.
    static let refineDepth = 60

    /// A word's ideal trace as scored: loop-tolerant, and resampled to match
    /// the stroke. Nil when a letter has no base-layer key.
    private func template(_ index: Int, centers: [CGPoint?],
                          stroke: GestureStroke) -> (vertices: [CGPoint], resampled: [CGPoint])? {
        guard var vertices = trace(index, centers: centers) else { return nil }
        if weights.loopBulge > 0 {
            vertices = Self.bulgeReversals(vertices, by: weights.loopBulge * stroke.keyHeight)
        }
        let resampled = Self.resample(vertices, count: Self.sampleCount)
        return resampled.count == Self.sampleCount ? (vertices, resampled) : nil
    }

    private func evaluate(index: Int,
                          stroke: GestureStroke,
                          centers: [CGPoint?],
                          sampled: [CGPoint],
                          normalized: [CGPoint],
                          strokeLength: CGFloat,
                          strokeTurns: Int,
                          keyCosts: [CGFloat],
                          allTerms: Bool,
                          gated: Bool = true) -> Terms? {
        // Length gate FIRST, computed without building anything: a three-letter
        // path cannot explain a long sweep. This is the only cheap rejection
        // available, and it has to come before the allocations below — scoring
        // every candidate in the endpoint buckets allocates four arrays each
        // and cost 65 ms per stroke before this gate was hoisted.
        guard let templateLength = templateLength(index, centers: centers) else { return nil }
        if gated, strokeLength > 0, templateLength > 0 {
            let ratio = templateLength / strokeLength
            guard ratio > 0.4, ratio < 2.5 else { return nil }
        }
        guard let (template, resampled) = template(index, centers: centers, stroke: stroke) else { return nil }

        var terms = Terms()
        terms.logFrequency = logFrequency[index]
        terms.lengthRatio = strokeLength > 0 && templateLength > 0
            ? abs(log(Double(templateLength / strokeLength))) : 0

        var location: CGFloat = 0
        for i in 0..<Self.sampleCount {
            location += sampled[i].distance(to: resampled[i])
        }
        location /= CGFloat(Self.sampleCount) * stroke.keyWidth
        terms.location = Double(location)
        // Until (unless) `refine` runs the real alignment: warping can only
        // shorten the distance, and by a similar share for most candidates.
        terms.warped = terms.location

        let templateShape = Self.normalizeShape(resampled)
        var shape: CGFloat = 0
        for i in 0..<Self.sampleCount {
            shape += normalized[i].distance(to: templateShape[i])
        }
        terms.shape = Double(shape / CGFloat(Self.sampleCount))

        // Endpoint fit, measured against this candidate's own first and last
        // keys. Jitter at the ends affects every candidate alike, so what
        // survives is the real difference — a word ending one key over pays for
        // it instead of buying its way past on frequency.
        let sequence = self.sequence(index)
        if let first = sequence.first, let last = sequence.last,
           let head = centers[Int(first)], let tail = centers[Int(last)] {
            terms.start = Double(sampled[0].distance(to: head) / stroke.keyWidth)
            terms.end = Double(sampled[Self.sampleCount - 1].distance(to: tail) / stroke.keyWidth)
        }

        if weights.coverage > 0 || allTerms {
            // Nearest approach of the stroke to each of the word's keys, less
            // half a key: passing anywhere over the key is free.
            let free = stroke.keyWidth / 2
            var coverage: CGFloat = 0
            for point in template {
                var nearest = CGFloat.greatestFiniteMagnitude
                for sample in sampled {
                    let d = point.distance(to: sample)
                    if d < nearest { nearest = d }
                }
                coverage += max(0, nearest - free) / stroke.keyWidth
            }
            terms.coverage = Double(coverage)
        }
        if weights.turns > 0 || allTerms {
            terms.turns = Double(abs(strokeTurns - Self.sharpTurns(resampled)))
        }
        if weights.visits > 0 || allTerms {
            terms.visits = Self.visits(sequence, keyCosts: keyCosts)
        }
        return terms
    }

    /// How far the finger was from each of the word's keys when it passed
    /// them IN ORDER: every letter is matched to one sample, no letter earlier
    /// than the one before it, minimising the summed squared distance (key
    /// widths, capped so one skipped letter cannot sink a long word alone).
    /// The index-aligned location channel assumes the finger moves at the
    /// template's pace; this asks only that the keys were visited in turn.
    private static func visits(_ sequence: ArraySlice<UInt8>, keyCosts: [CGFloat]) -> Double {
        withUnsafeTemporaryAllocation(of: CGFloat.self, capacity: sampleCount) { total in
            total.initialize(repeating: 0)
            return keyCosts.withUnsafeBufferPointer { keyCosts in
                for id in sequence {
                    let row = Int(id) * sampleCount
                    var best = CGFloat.greatestFiniteMagnitude
                    for i in 0..<sampleCount {
                        let before = total[i]
                        if before < best { best = before }
                        total[i] = best + keyCosts[row + i]
                    }
                }
                return Double(total.min() ?? 0)
            }
        }
    }

    /// Capped squared distance from every letter's key to every sample, a row
    /// per letter id. Every candidate asks for these, so they are worked out
    /// once per stroke.
    private static func keyCosts(centers: [CGPoint?], sampled: [CGPoint], keyWidth: CGFloat) -> [CGFloat] {
        centers.flatMap { centre -> [CGFloat] in
            // A letter with no key: its words are rejected before this is read.
            guard let centre else { return Array(repeating: visitCap, count: sampled.count) }
            return sampled.map { sample in
                let dx = (sample.x - centre.x) / keyWidth
                let dy = (sample.y - centre.y) / keyWidth
                return min(dx * dx + dy * dy, visitCap)
            }
        }
    }

    /// Squared key widths at which a letter counts as simply not visited.
    private static let visitCap: CGFloat = 4

    /// Everything the score weighs for one candidate, before weighting.
    /// Distances are in key widths (shape in normalised units).
    public struct Terms: Sendable, Equatable {
        public var location = 0.0
        /// The location distance under dynamic time warping: the finger may
        /// linger or hurry along part of the path. Computed only for the
        /// shortlist (`refine`); equals `location` until then.
        public var warped = 0.0
        public var shape = 0.0
        public var start = 0.0
        public var end = 0.0
        public var coverage = 0.0
        public var turns = 0.0
        public var visits = 0.0
        /// |ln(template length / stroke length)|.
        public var lengthRatio = 0.0
        public var logFrequency = 0.0
    }

    func score(_ terms: Terms) -> Double {
        weights.frequency * terms.logFrequency
            - weights.location * terms.location
            - weights.shape * terms.shape
            - weights.endpoint * (terms.start + terms.end)
            - weights.coverage * terms.coverage
            - weights.turns * terms.turns
            - weights.warped * terms.warped
            - weights.visits * terms.visits
            - weights.length * terms.lengthRatio
    }

    /// The top `limit` candidates with every term computed, for the bench's
    /// weight fitting.
    public func decodeTerms(_ stroke: GestureStroke, limit: Int) -> [(candidate: GestureCandidate, terms: Terms)] {
        var collected: [(candidate: GestureCandidate, terms: Terms)] = []
        _ = decode(stroke, limit: limit) { collected.append(($0, $1)) }
        return collected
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
        guard let templateLength = templateLength(index, centers: centers),
              var terms = evaluate(index: index, stroke: stroke, centers: centers, sampled: sampled,
                                   normalized: normalized, strokeLength: strokeLength,
                                   strokeTurns: Self.sharpTurns(sampled),
                                   keyCosts: Self.keyCosts(centers: centers, sampled: sampled,
                                                           keyWidth: stroke.keyWidth),
                                   allTerms: true, gated: false),
              let template = template(index, centers: centers, stroke: stroke) else { return nil }
        terms.warped = Double(Self.warpedDistance(sampled, template.resampled)
                              / (CGFloat(Self.sampleCount) * stroke.keyWidth))
        let sequence = self.sequence(index)
        let ratio = strokeLength > 0 ? templateLength / strokeLength : 0
        let tolerance = endpointRadius * stroke.keyWidth
        let passesEndpoints = sequence.first.flatMap { centers[Int($0)] }
            .map { sampled[0].distance(to: $0) <= tolerance } ?? false
            && sequence.last.flatMap { centers[Int($0)] }
            .map { sampled[Self.sampleCount - 1].distance(to: $0) <= tolerance } ?? false
        return Explanation(word: words[index], location: terms.location, shape: terms.shape,
                           endpoints: terms.start + terms.end, logFrequency: terms.logFrequency,
                           lengthRatio: Double(ratio), score: score(terms),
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
        let sequence = self.sequence(index)
        guard let firstId = sequence.first, let start = centers[Int(firstId)] else { return nil }
        var previous = start
        var total: CGFloat = 0
        for id in sequence.dropFirst() {
            guard let centre = centers[Int(id)] else { return nil }
            total += previous.distance(to: centre)
            previous = centre
        }
        return total
    }

    /// A word's ideal trace: the polyline through its letters' key centres.
    /// Nil when the word uses a letter with no base-layer key (щ, ъ are
    /// long-press only, so they cannot be swiped at all).
    private func trace(_ index: Int, centers: [CGPoint?]) -> [CGPoint]? {
        let sequence = self.sequence(index)
        var points: [CGPoint] = []
        points.reserveCapacity(sequence.count)
        for id in sequence {
            guard let centre = centers[Int(id)] else { return nil }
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

    /// Dynamic time warping distance between two equal-length polylines with
    /// a Sakoe-Chiba band of `band` samples, so alignment may slip but not
    /// run away. Returns the summed matched distance (comparable to the
    /// index-aligned sum when the paths line up).
    static func warpedDistance(_ a: [CGPoint], _ b: [CGPoint], band: Int = 6) -> CGFloat {
        let n = a.count, m = b.count
        guard n > 0, m > 0 else { return 0 }
        let inf = CGFloat.greatestFiniteMagnitude
        var previous = [CGFloat](repeating: inf, count: m + 1)
        var current = [CGFloat](repeating: inf, count: m + 1)
        previous[0] = 0
        for i in 1...n {
            current[0] = inf
            let low = max(1, i - band), high = min(m, i + band)
            if low > 1 { for j in 1..<low { current[j] = inf } }
            for j in low...high {
                let cost = a[i - 1].distance(to: b[j - 1])
                current[j] = cost + min(previous[j], previous[j - 1], current[j - 1])
            }
            if high < m { for j in (high + 1)...m { current[j] = inf } }
            swap(&previous, &current)
        }
        return previous[m]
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
        guard let url = SharedData.url("swipe-words", "tsv"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        // Parsed straight from the mapped bytes: no whole-file String and no
        // per-line split arrays, which left ~5 MB of the keyboard's heap
        // dirty after a parse that only keeps the entries.
        var entries: [(word: String, frequency: Int)] = []
        entries.reserveCapacity(40_000)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            var lineStart = 0
            while lineStart < bytes.count {
                var tab = -1, end = lineStart
                while end < bytes.count, bytes[end] != 0x0A {
                    if bytes[end] == 0x09, tab < 0 { tab = end }
                    end += 1
                }
                if tab > lineStart, tab + 1 < end {
                    var frequency = 0, valid = true
                    for i in (tab + 1)..<end {
                        let digit = Int(bytes[i]) - 0x30
                        guard digit >= 0, digit <= 9 else { valid = false; break }
                        frequency = frequency * 10 + digit
                    }
                    if valid {
                        let word = String(decoding: UnsafeBufferPointer(rebasing: bytes[lineStart..<tab]),
                                          as: UTF8.self)
                        entries.append((word, frequency))
                    }
                }
                lineStart = end + 1
            }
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
        // A word can be both theirs and the dictionary's. Listed twice it would
        // show up as its own alternative; it keeps the better frequency.
        var added = Set(extraWords).subtracting(excluding)
        if !added.isEmpty {
            for i in entries.indices where added.remove(entries[i].word) != nil {
                entries[i].frequency = max(entries[i].frequency, userWordFrequency)
            }
            entries += added.sorted().map { ($0, userWordFrequency) }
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
