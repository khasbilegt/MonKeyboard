import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One recorded swipe with the word it was meant to be.
///
/// This is the unit the decoder is judged on: everything the decoder saw
/// (the finger path with timing, the key geometry it was drawn over, its own
/// candidate list) plus a label and where that label came from. Stored as one
/// JSON object per line so files append cheaply from the keyboard and read
/// trivially from anywhere else.
public struct SwipeSample: Codable, Sendable, Identifiable, Equatable {

    /// How the label was obtained — decides how much to trust it.
    public enum LabelSource: String, Codable, Sendable, CaseIterable {
        /// The playground showed the word and the user swiped it. Ground truth.
        case prompt
        /// The user tapped an alternative in the bar right after the swipe.
        /// Strong: the alternatives are the decoder's own runners-up, so this is
        /// "right word, wrong rank".
        case picked
        /// The user deleted the swiped word whole and entered another word next.
        /// Weak: they may simply have changed their mind. Kept apart in reports
        /// and pre-filtered by `GestureStroke.plausiblyEncodes`.
        case retyped
    }

    public struct Candidate: Codable, Sendable, Equatable {
        public var word: String
        public var score: Double
        public init(word: String, score: Double) {
            self.word = word
            self.score = score
        }
    }

    public var id: UUID
    /// The playground session this belongs to; nil for passively collected
    /// corrections.
    public var sessionID: UUID?
    public var recordedAt: Date
    /// The intended word, lowercased.
    public var label: String
    public var source: LabelSource
    /// What the keyboard actually wrote (as cased on screen).
    public var committed: String
    public var candidates: [Candidate]
    /// `[x, y, t]` per touch sample, keyboard-view points and seconds since
    /// touch-down (t is 0 for every point when timing was not captured).
    public var points: [[Double]]
    /// Letter → `[x, y]` key centre, the geometry the stroke was drawn over.
    public var keyCenters: [String: [Double]]
    public var keyWidth: Double
    public var keyHeight: Double
    /// Width of the keyboard view — landscape, iPad and Split View all change
    /// it, and with it every number above.
    public var layoutWidth: Double
    /// App build number the stroke was decoded by.
    public var build: String?
    /// Set when this swipe's arrival rewrote the swipe before it (post-
    /// correction): what that previous word became. Its own sample keeps the
    /// word as first committed, so the final text of a session is each
    /// sample's `committed`, overridden by the next sample's `revisedPrevious`.
    public var revisedPrevious: String?
    /// The learned touch offset taken out of this stroke before decoding,
    /// `[dx, dy]` in key units (`TouchOffset`). `points` stay raw, as touched.
    public var touchOffset: [Double]?

    public init(id: UUID = UUID(),
                sessionID: UUID?,
                recordedAt: Date = Date(),
                label: String,
                source: LabelSource,
                committed: String,
                stroke: GestureStroke,
                candidates: [GestureCandidate],
                layoutWidth: Double,
                build: String?,
                revisedPrevious: String? = nil,
                touchOffset: TouchOffset? = nil) {
        self.id = id
        self.sessionID = sessionID
        self.recordedAt = recordedAt
        self.label = label.lowercased()
        self.source = source
        self.committed = committed
        self.candidates = candidates.map { Candidate(word: $0.word, score: $0.score) }
        let times = stroke.timestamps
        self.points = stroke.points.enumerated().map { index, point in
            [Double(point.x), Double(point.y), times.isEmpty ? 0 : times[index]]
        }
        var centers: [String: [Double]] = [:]
        for (letter, centre) in stroke.keyCenters {
            centers[String(letter)] = [Double(centre.x), Double(centre.y)]
        }
        self.keyCenters = centers
        self.keyWidth = Double(stroke.keyWidth)
        self.keyHeight = Double(stroke.keyHeight)
        self.layoutWidth = layoutWidth
        self.build = build
        self.revisedPrevious = revisedPrevious
        self.touchOffset = touchOffset.map { [$0.dx, $0.dy] }
    }

    /// The stroke exactly as the decoder received it, for replay.
    public var stroke: GestureStroke {
        var centers: [Character: CGPoint] = [:]
        for (letter, xy) in keyCenters where xy.count == 2 {
            guard let character = letter.first else { continue }
            centers[character] = CGPoint(x: xy[0], y: xy[1])
        }
        let pts = points.filter { $0.count >= 2 }
        return GestureStroke(
            points: pts.map { CGPoint(x: $0[0], y: $0[1]) },
            timestamps: pts.map { $0.count > 2 ? $0[2] : 0 },
            keyCenters: centers,
            keyWidth: CGFloat(keyWidth),
            keyHeight: CGFloat(keyHeight)
        )
    }

    /// 1-based position of the label in the recorded candidate list, nil if
    /// the decoder never offered it.
    public var recordedRank: Int? {
        candidates.firstIndex { $0.word.lowercased() == label }.map { $0 + 1 }
    }

    /// Whether the keyboard wrote the intended word.
    public var wasCorrect: Bool { committed.lowercased() == label }

    /// Stroke duration in seconds, 0 when timing was not captured.
    public var duration: TimeInterval {
        guard let first = points.first, let last = points.last,
              first.count > 2, last.count > 2 else { return 0 }
        return last[2] - first[2]
    }
}

/// A playground run: one prompt paragraph swiped word by word.
public struct SwipeSession: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    /// The paragraph as shown.
    public var prompt: String
    /// The prompt's words, punctuation stripped and lowercased — the labels,
    /// in order.
    public var words: [String]

    public init(id: UUID = UUID(), startedAt: Date = Date(), endedAt: Date? = nil,
                prompt: String) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.prompt = prompt
        self.words = Self.words(of: prompt)
    }

    /// Split a paragraph into label words: whitespace-separated, punctuation
    /// trimmed from both ends, lowercased, empties dropped.
    public static func words(of paragraph: String) -> [String] {
        paragraph.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map { normalize(String($0)) }
            .filter { !$0.isEmpty }
    }

    /// The comparison form of a word: lowercased, no leading/trailing
    /// punctuation. The keyboard capitalises sentence starts and the prompt
    /// carries full stops; neither is the decoder's doing.
    public static func normalize(_ word: String) -> String {
        word.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
            .lowercased()
    }
}

/// Where recordings live and how the keyboard learns what to label them.
///
/// Files sit in the App Group container, `SwipeRecordings/`: one `.jsonl` of
/// samples per session next to a `.json` with the session itself, and a single
/// `corrections.jsonl` for passively collected samples. The keyboard can only
/// reach the container with Full Access — without it, nothing is recorded.
///
/// The live handshake is two shared-defaults keys: the app writes the active
/// session id and the word it is currently expecting; the keyboard reads them
/// when a swipe commits. Defaults are the right channel because the app
/// updates the target on every text change and the keyboard only needs the
/// latest value.
public final class SwipeRecordingStore: @unchecked Sendable {

    public enum Keys {
        public static let sessionID = "swipeRecording.sessionID"
        public static let targetWord = "swipeRecording.targetWord"
        /// When the target was published, seconds since 1970.
        public static let publishedAt = "swipeRecording.publishedAt"
    }

    public let directory: URL
    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()
    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()

    public static let folderName = "SwipeRecordings"
    public static let correctionsFileName = "corrections.jsonl"

    /// Where the folder lives inside the App Group container. Under `Library`
    /// on purpose: Apple's device file service (devicectl) can only reach
    /// `Library`, `Documents` and `tmp` in a container, so a folder at the
    /// container root cannot be pulled from the phone headlessly. Build 111
    /// wrote it at the root; `shared()` moves that folder here once.
    public static let containerSubpath = "Library/" + folderName

    /// In the App Group container, so the keyboard writes what the app reads.
    /// Unsigned development builds carry no App Group entitlement and get an
    /// app-local Application Support folder instead (same fallback as
    /// `UserStore`, and enough for the simulator). The keyboard without Full
    /// Access has no container either and gets nil: a file only it could read
    /// is not a recording.
    public static func shared() -> SwipeRecordingStore? {
        if let container = AppGroup.containerURL {
            let directory = container.appendingPathComponent(containerSubpath)
            migrateLegacyFolder(in: container, to: directory)
            return SwipeRecordingStore(directory: directory)
        }
        guard Bundle.main.bundleURL.pathExtension != "appex",
              let support = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
              ).first else { return nil }
        return SwipeRecordingStore(directory: support.appendingPathComponent(folderName))
    }

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Recordings made by build 111 sit at `<container>/SwipeRecordings`.
    /// Move them under Library once; if both the app and the keyboard race
    /// here, the loser finds nothing to move. Files that would collide are
    /// left in place rather than overwritten.
    static func migrateLegacyFolder(in container: URL, to directory: URL) {
        let legacy = container.appendingPathComponent(folderName)
        let manager = FileManager.default
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: legacy.path, isDirectory: &isDirectory), isDirectory.boolValue else { return }
        if !manager.fileExists(atPath: directory.path) {
            try? manager.createDirectory(at: directory.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? manager.moveItem(at: legacy, to: directory)) != nil { return }
        }
        // Destination exists (or the move failed): merge file by file.
        for url in (try? manager.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil)) ?? [] {
            let target = directory.appendingPathComponent(url.lastPathComponent)
            guard !manager.fileExists(atPath: target.path) else { continue }
            try? manager.moveItem(at: url, to: target)
        }
        if ((try? manager.contentsOfDirectory(atPath: legacy.path)) ?? []).isEmpty {
            try? manager.removeItem(at: legacy)
        }
    }

    // MARK: Live prompt handshake

    public struct ActivePrompt: Equatable, Sendable {
        public var sessionID: UUID
        public var target: String
        public init(sessionID: UUID, target: String) {
            self.sessionID = sessionID
            self.target = target
        }
    }

    /// How long a published prompt stays live without the playground renewing
    /// it. The playground renews it on every text change and on a timer, so a
    /// running session never lapses mid-sentence.
    public static let promptLifetime: TimeInterval = 120

    /// What the playground is currently asking for, if a session is running.
    ///
    /// A prompt lapses after `promptLifetime`. The app withdraws it when a
    /// session ends, but an app killed or suspended mid-session never gets to,
    /// and the prompt then stood for good: every swipe in every app was
    /// recorded as that session's last word (199 strokes over seven weeks,
    /// found 2026-12-22). A prompt with no timestamp is one left behind by a
    /// build that could do that, so it counts as lapsed too.
    public static func activePrompt(in defaults: UserDefaults?, now: Date = Date()) -> ActivePrompt? {
        guard let defaults,
              let published = defaults.object(forKey: Keys.publishedAt) as? Double,
              (0..<promptLifetime).contains(now.timeIntervalSince1970 - published),
              let raw = defaults.string(forKey: Keys.sessionID), let id = UUID(uuidString: raw),
              let target = defaults.string(forKey: Keys.targetWord), !target.isEmpty
        else { return nil }
        return ActivePrompt(sessionID: id, target: target)
    }

    /// Publish (or, with nil, withdraw) the word the keyboard should label the
    /// next swipe with.
    public static func setActivePrompt(_ prompt: ActivePrompt?, in defaults: UserDefaults?,
                                       now: Date = Date()) {
        guard let defaults else { return }
        if let prompt {
            defaults.set(prompt.sessionID.uuidString, forKey: Keys.sessionID)
            defaults.set(prompt.target, forKey: Keys.targetWord)
            defaults.set(now.timeIntervalSince1970, forKey: Keys.publishedAt)
        } else {
            defaults.removeObject(forKey: Keys.sessionID)
            defaults.removeObject(forKey: Keys.targetWord)
            defaults.removeObject(forKey: Keys.publishedAt)
        }
    }

    // MARK: Files

    public func samplesURL(for sessionID: UUID?) -> URL {
        guard let sessionID else {
            return directory.appendingPathComponent(Self.correctionsFileName)
        }
        return directory.appendingPathComponent("\(sessionID.uuidString).jsonl")
    }

    public func sessionURL(for sessionID: UUID) -> URL {
        directory.appendingPathComponent("\(sessionID.uuidString).json")
    }

    /// Append one sample to its session file (or the corrections file).
    /// Atomic enough for the purpose: one writer per file at a time, one
    /// line per call, and a torn line is skipped on read. A sample for a
    /// session that is gone (deleted or cancelled in the app) is dropped:
    /// writing it would bring back a file the app no longer lists.
    public func append(_ sample: SwipeSample) {
        if let id = sample.sessionID,
           !FileManager.default.fileExists(atPath: sessionURL(for: id).path) { return }
        guard var line = try? encoder.encode(sample) else { return }
        line.append(0x0A)
        let url = samplesURL(for: sample.sessionID)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: url)
        }
    }

    public func save(_ session: SwipeSession) {
        guard let data = try? encoder.encode(session) else { return }
        try? data.write(to: sessionURL(for: session.id), options: .atomic)
    }

    public func session(_ id: UUID) -> SwipeSession? {
        Self.loadSession(from: sessionURL(for: id))
    }

    static func loadSession(from url: URL) -> SwipeSession? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(SwipeSession.self, from: data)
    }

    /// All sessions, newest first.
    public func sessions() -> [SwipeSession] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap(Self.loadSession(from:))
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// Samples of one session, or the passive corrections when nil.
    public func samples(in sessionID: UUID?) -> [SwipeSample] {
        Self.loadSamples(from: samplesURL(for: sessionID))
    }

    /// Parse a `.jsonl` file; malformed lines are skipped, not fatal.
    public static func loadSamples(from url: URL) -> [SwipeSample] {
        loadLines(from: url).compactMap(\.sample)
    }

    /// Every line with the sample on it, nil if this build cannot read it.
    static func loadLines(from url: URL) -> [(sample: SwipeSample?, line: Data)] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return data.split(separator: 0x0A).map { line in
            (try? decoder.decode(SwipeSample.self, from: line), Data(line))
        }
    }

    public func delete(sessionID: UUID) {
        try? FileManager.default.removeItem(at: sessionURL(for: sessionID))
        try? FileManager.default.removeItem(at: samplesURL(for: sessionID))
    }

    public func deleteCorrections() {
        try? FileManager.default.removeItem(at: samplesURL(for: nil))
    }

    /// Every file worth exporting: session metadata, session samples, the
    /// corrections file. Samples whose session is gone are left out: the app
    /// neither lists them nor lets them be deleted, so nobody could know they
    /// were sharing them.
    public func exportURLs() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil)) ?? []
        let names = Set(urls.map(\.lastPathComponent))
        return urls
            .filter { url in
                switch url.pathExtension {
                case "json": return true
                case "jsonl":
                    return url.lastPathComponent == Self.correctionsFileName
                        || names.contains(url.deletingPathExtension().lastPathComponent + ".json")
                default: return false
                }
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}

/// Re-decode recorded strokes with a decoder and score it.
///
/// This is the whole point of recording: a change to the decoder is judged by
/// running the same strokes through the old and the new one, not by swiping
/// on a phone and forming an impression. Everything here is deterministic.
public struct GestureReplay: Sendable {

    public struct Outcome: Sendable {
        public var sample: SwipeSample
        public var candidates: [GestureCandidate]
        /// 1-based rank of the label among the fresh candidates; nil if absent.
        public var rank: Int?
        /// The label is not in the decoder's vocabulary at all.
        public var outOfVocabulary: Bool
        public var decodeMilliseconds: Double
    }

    public struct Report: Sendable {
        public var outcomes: [Outcome]
        public var total: Int { outcomes.count }
        public var outOfVocabulary: Int { outcomes.filter(\.outOfVocabulary).count }
        /// In-vocabulary samples — the only ones a scoring change can move.
        public var scoreable: Int { total - outOfVocabulary }
        public var top1: Int { outcomes.filter { $0.rank == 1 }.count }
        public var top3: Int { outcomes.filter { ($0.rank ?? 99) <= 3 }.count }
        public var meanReciprocalRank: Double {
            guard scoreable > 0 else { return 0 }
            let sum = outcomes.filter { !$0.outOfVocabulary }
                .reduce(0.0) { $0 + ($1.rank.map { 1.0 / Double($0) } ?? 0) }
            return sum / Double(scoreable)
        }
        public var meanDecodeMilliseconds: Double {
            guard total > 0 else { return 0 }
            return outcomes.reduce(0) { $0 + $1.decodeMilliseconds } / Double(total)
        }
        public var misses: [Outcome] { outcomes.filter { $0.rank != 1 && !$0.outOfVocabulary } }

        /// Fraction of in-vocabulary samples decoded right first time.
        public var top1Rate: Double { scoreable > 0 ? Double(top1) / Double(scoreable) : 0 }
        public var top3Rate: Double { scoreable > 0 ? Double(top3) / Double(scoreable) : 0 }

        /// Multi-line human summary.
        public var summary: String {
            var lines: [String] = []
            lines.append("samples: \(total)  in-vocab: \(scoreable)  OOV: \(outOfVocabulary)")
            lines.append(String(format: "top-1: %d/%d = %.1f%%   top-3: %d/%d = %.1f%%   MRR: %.3f   decode: %.2f ms",
                                top1, scoreable, top1Rate * 100, top3, scoreable, top3Rate * 100,
                                meanReciprocalRank, meanDecodeMilliseconds))
            return lines.joined(separator: "\n")
        }
    }

    /// Decode every sample afresh with `decoder`.
    public static func run(_ samples: [SwipeSample], decoder: GestureDecoder, limit: Int = 5) -> Report {
        var outcomes: [Outcome] = []
        outcomes.reserveCapacity(samples.count)
        for sample in samples {
            let started = Date()
            let candidates = decoder.decode(sample.stroke, limit: limit)
            let elapsed = Date().timeIntervalSince(started) * 1000
            let rank = candidates.firstIndex { $0.word.lowercased() == sample.label }.map { $0 + 1 }
            outcomes.append(Outcome(sample: sample, candidates: candidates, rank: rank,
                                    outOfVocabulary: !decoder.contains(sample.label),
                                    decodeMilliseconds: elapsed))
        }
        return Report(outcomes: outcomes)
    }
}
