import CoreGraphics
import Foundation
import Testing
@testable import MonKeyboardKit

/// The recording pipeline: a stroke becomes a sample, a sample survives the
/// file, and a replay scores it the way the keyboard did. Real recordings
/// are replayed by `swipe-bench`; these fix the format and the arithmetic.
@Suite struct SwipeRecordingTests {

    private static let unit: CGFloat = 32
    private static let rowHeight: CGFloat = 54
    private static let keyCenters: [Character: CGPoint] = {
        var centers: [Character: CGPoint] = [:]
        let rows = [Array("фцужэнгшүзке"), Array("йыбөахролдпю"), Array("ячёсмитьв")]
        for (r, row) in rows.enumerated() {
            let lead: CGFloat = r == 2 ? 1.5 : 0
            for (i, character) in row.enumerated() {
                centers[character] = CGPoint(x: (CGFloat(i) + lead) * unit + unit / 2,
                                             y: rowHeight * (CGFloat(r) + 0.5))
            }
        }
        return centers
    }()

    private func stroke(_ word: String) -> GestureStroke {
        var points: [CGPoint] = []
        let centers = word.compactMap { Self.keyCenters[$0] }
        for (a, b) in zip(centers, centers.dropFirst()) {
            let steps = max(Int(a.distance(to: b) / 3), 1)
            for step in 0..<steps {
                let t = CGFloat(step) / CGFloat(steps)
                points.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        if let last = centers.last { points.append(last) }
        let times = points.indices.map { Double($0) * 0.008 }
        return GestureStroke(points: points, timestamps: times, keyCenters: Self.keyCenters,
                             keyWidth: Self.unit, keyHeight: Self.rowHeight)
    }

    private func temporaryStore() -> SwipeRecordingStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("swipe-recording-tests-\(UUID().uuidString)")
        return SwipeRecordingStore(directory: directory)
    }

    @Test func sampleRoundTripsThroughTheStore() throws {
        let store = temporaryStore()
        let session = SwipeSession(prompt: "Сайн байна уу. Би ахад залгасан.")
        store.save(session)
        #expect(session.words == ["сайн", "байна", "уу", "би", "ахад", "залгасан"])

        let original = stroke("ахад")
        let candidates = [GestureCandidate(word: "ахмад", score: 2.4),
                          GestureCandidate(word: "ахад", score: 2.1)]
        let sample = SwipeSample(sessionID: session.id, label: "Ахад", source: .prompt,
                                 committed: "Ахмад", stroke: original, candidates: candidates,
                                 layoutWidth: 393, build: "109")
        store.append(sample)
        store.append(sample) // a second line, to prove appending

        let loaded = store.samples(in: session.id)
        #expect(loaded.count == 2)
        let back = try #require(loaded.first)
        #expect(back.label == "ахад", "labels are stored lowercased")
        #expect(back.committed == "Ахмад")
        #expect(back.wasCorrect == false)
        #expect(back.recordedRank == 2)
        #expect(back.stroke.points.count == original.points.count)
        #expect(back.stroke.timestamps.count == original.points.count)
        #expect(back.stroke.keyCenters["д"] == Self.keyCenters["д"])
        #expect(back.stroke.keyWidth == Self.unit)
        #expect(back.duration > 0)
        #expect(back.revisedPrevious == nil, "only set when a revision happened")

        #expect(store.sessions().map(\.id) == [session.id])
        #expect(store.exportURLs().count == 2, "the session file and its samples")
        store.delete(sessionID: session.id)
        #expect(store.sessions().isEmpty)
        #expect(store.samples(in: session.id).isEmpty)
    }

    /// Build 111 wrote the folder at the container root, where devicectl
    /// cannot reach it. The store moves it under Library once, merging into
    /// anything already there without overwriting.
    @Test func legacyRootFolderMovesUnderLibrary() throws {
        let container = FileManager.default.temporaryDirectory
            .appendingPathComponent("swipe-container-\(UUID().uuidString)")
        let legacy = container.appendingPathComponent(SwipeRecordingStore.folderName)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: legacy.appendingPathComponent("a.jsonl"))
        let target = container.appendingPathComponent(SwipeRecordingStore.containerSubpath)

        SwipeRecordingStore.migrateLegacyFolder(in: container, to: target)
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("a.jsonl").path))
        #expect(!FileManager.default.fileExists(atPath: legacy.path), "legacy folder should be gone")

        // A second legacy folder appearing later merges without clobbering.
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("older".utf8).write(to: legacy.appendingPathComponent("a.jsonl"))
        try Data("new".utf8).write(to: legacy.appendingPathComponent("b.jsonl"))
        SwipeRecordingStore.migrateLegacyFolder(in: container, to: target)
        #expect(String(data: try Data(contentsOf: target.appendingPathComponent("a.jsonl")), encoding: .utf8) == "old")
        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("b.jsonl").path))
    }

    @Test func correctionsLiveInTheirOwnFile() {
        let store = temporaryStore()
        let sample = SwipeSample(sessionID: nil, label: "байна", source: .picked,
                                 committed: "байгаа", stroke: stroke("байна"),
                                 candidates: [], layoutWidth: 393, build: nil)
        store.append(sample)
        #expect(store.samples(in: nil).count == 1)
        #expect(store.sessions().isEmpty)
        store.deleteCorrections()
        #expect(store.samples(in: nil).isEmpty)
    }

    @Test func tornLinesAreSkippedNotFatal() throws {
        let store = temporaryStore()
        let url = store.samplesURL(for: nil)
        let sample = SwipeSample(sessionID: nil, label: "нар", source: .retyped,
                                 committed: "нэр", stroke: stroke("нар"),
                                 candidates: [], layoutWidth: 393, build: nil)
        store.append(sample)
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"id\":\"half".utf8))
        try handle.close()
        #expect(store.samples(in: nil).count == 1)
    }

    @Test func activePromptHandshake() {
        let defaults = UserDefaults(suiteName: "swipe-recording-tests-\(UUID().uuidString)")!
        #expect(SwipeRecordingStore.activePrompt(in: defaults) == nil)
        let id = UUID()
        SwipeRecordingStore.setActivePrompt(.init(sessionID: id, target: "байна"), in: defaults)
        #expect(SwipeRecordingStore.activePrompt(in: defaults) == .init(sessionID: id, target: "байна"))
        SwipeRecordingStore.setActivePrompt(nil, in: defaults)
        #expect(SwipeRecordingStore.activePrompt(in: defaults) == nil)
    }

    /// A session the app never got to end (killed, suspended) must not go on
    /// labelling — and recording — everyday swipes.
    @Test func anAbandonedPromptLapses() {
        let defaults = UserDefaults(suiteName: "swipe-recording-tests-\(UUID().uuidString)")!
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let prompt = SwipeRecordingStore.ActivePrompt(sessionID: UUID(), target: "санал")
        SwipeRecordingStore.setActivePrompt(prompt, in: defaults, now: start)
        let lifetime = SwipeRecordingStore.promptLifetime
        #expect(SwipeRecordingStore.activePrompt(in: defaults, now: start + lifetime - 1) == prompt)
        #expect(SwipeRecordingStore.activePrompt(in: defaults, now: start + lifetime + 1) == nil)
        // Renewed by the next text change in the playground.
        SwipeRecordingStore.setActivePrompt(prompt, in: defaults, now: start + lifetime - 1)
        #expect(SwipeRecordingStore.activePrompt(in: defaults, now: start + lifetime + 1) == prompt)
    }

    /// Prompts stuck by earlier builds carry no timestamp; updating heals them.
    @Test func aPromptWithoutATimestampIsDead() {
        let defaults = UserDefaults(suiteName: "swipe-recording-tests-\(UUID().uuidString)")!
        defaults.set(UUID().uuidString, forKey: SwipeRecordingStore.Keys.sessionID)
        defaults.set("санал", forKey: SwipeRecordingStore.Keys.targetWord)
        #expect(SwipeRecordingStore.activePrompt(in: defaults) == nil)
    }

    @Test func samplesForADeletedSessionAreDropped() {
        let store = SwipeRecordingStore(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("swipe-recording-tests-\(UUID().uuidString)"))
        let session = SwipeSession(prompt: "сайн байна")
        let sample = SwipeSample(sessionID: session.id, label: "сайн", source: .prompt,
                                 committed: "сайн", stroke: stroke("сайн"),
                                 candidates: [], layoutWidth: 393, build: nil)
        store.save(session)
        store.append(sample)
        #expect(store.samples(in: session.id).count == 1)
        store.delete(sessionID: session.id)
        store.append(sample)
        #expect(!FileManager.default.fileExists(atPath: store.samplesURL(for: session.id).path))
    }

    @Test func replayScoresSamplesAgainstTheirLabels() throws {
        let decoder = try #require(GestureDecoder.bundled())
        var samples: [SwipeSample] = []
        for word in ["байна", "монгол", "улсын", "сайхан"] {
            samples.append(SwipeSample(sessionID: nil, label: word, source: .prompt,
                                       committed: word, stroke: stroke(word),
                                       candidates: [], layoutWidth: 393, build: nil))
        }
        // A label the vocabulary cannot contain is reported apart, not as a miss.
        samples.append(SwipeSample(sessionID: nil, label: "фцужэ", source: .prompt,
                                   committed: "?", stroke: stroke("фцужэ"),
                                   candidates: [], layoutWidth: 393, build: nil))
        let report = GestureReplay.run(samples, decoder: decoder)
        #expect(report.total == 5)
        #expect(report.outOfVocabulary == 1)
        #expect(report.scoreable == 4)
        #expect(report.top1 == 4, "ideal traces of common words decode: \(report.misses.map(\.sample.label))")
        #expect(report.top1Rate == 1)
        #expect(report.meanReciprocalRank == 1)
        #expect(report.summary.contains("top-1: 4/4"))
    }

    /// The weak-label filter: a swipe that started on а and ended on д can
    /// plausibly have meant ахад; it cannot have meant монгол.
    @Test func plausibilityChecksTheEndpoints() {
        let s = stroke("ахад")
        #expect(s.plausiblyEncodes("ахад"))
        #expect(s.plausiblyEncodes("ахмад"), "same endpoints — the filter is not a decoder")
        #expect(s.plausiblyEncodes("ард"))
        #expect(!s.plausiblyEncodes("монгол"), "м is a row down and a key over from а")
        #expect(!s.plausiblyEncodes("сайн"), "ends on н, nowhere near д")
        #expect(!s.plausiblyEncodes("ах"), "ends on х, four keys short of д")
        #expect(!s.plausiblyEncodes(""))
    }

    /// Injected weights must actually change the score, or the bench's grid
    /// search is theatre.
    @Test func weightsAreInjectable() throws {
        let entries = try #require(GestureDecoder.bundledEntries())
        let frequencyBlind = GestureDecoder(entries: entries, weights: .init(frequency: 0))
        let words = frequencyBlind.decode(stroke("ахад"), limit: 3).map(\.word)
        #expect(words.first == "ахад",
                "with no frequency prior the exact trace must win, got \(words)")
        #expect(GestureDecoder.Weights.default == GestureDecoder.Weights(
            shape: 3.0, location: 2.85, frequency: 0.92, endpoint: 1.15,
            coverage: 0, turns: 0, loopBulge: 0.25, warped: 4.35, visits: 0.57, length: 2.9),
            "the shipping weights are fitted on recordings — refit, don't nudge")
    }

    /// The terms the fit sees are the ones the score is made of.
    @Test func decodeTermsReproducesTheScore() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let s = stroke("монгол")
        let plain = decoder.decode(s, limit: 10)
        let detailed = decoder.decodeTerms(s, limit: 10)
        #expect(plain == detailed.map(\.candidate))
        for (candidate, terms) in detailed {
            #expect(abs(decoder.score(terms) - candidate.score) < 1e-9)
            #expect(terms.warped <= terms.location + 1e-9, "warping can only shorten the distance")
            #expect(candidate.logFrequency == decoder.logFrequency(of: candidate.word))
        }
        let top = try #require(detailed.first)
        #expect(top.candidate.word == "монгол")
        #expect(top.terms.visits < 0.2, "an exact trace passes every key in order")
    }
}

/// The context rerank swaps the unigram prior for the trigram, so a swipe
/// after "сайн" prefers байна over a geometrically equal rival.
@Suite struct GestureContextTests {
    @Test func previousWordsPromoteTheLikelyContinuation() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let model = try #require(ContextModel.bundled, "context.klm missing")
        // байдал ahead on geometry by a hair; both are common words.
        let candidates = [GestureCandidate(word: "байдал", score: 1.00),
                          GestureCandidate(word: "байна", score: 0.95)]
        let plain = GestureContext.rerank(candidates, context: [], model: model, decoder: decoder)
        #expect(plain.first?.word == "байдал", "no context, no change")
        let ranked = GestureContext.rerank(candidates, context: ["сайн"], model: model, decoder: decoder)
        #expect(ranked.first?.word == "байна", "got \(ranked.map(\.word))")
    }

    @Test func unknownWordsKeepTheirScore() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let model = try #require(ContextModel.bundled)
        let candidates = [GestureCandidate(word: "фцужэ", score: 1.0),
                          GestureCandidate(word: "байна", score: -50)]
        let ranked = GestureContext.rerank(candidates, context: ["сайн"], model: model, decoder: decoder)
        #expect(ranked.first?.word == "фцужэ", "a word outside both models is left alone")
    }
}

/// Post-correction: the next swipe may rewrite the previous one when the pair
/// reads better that way.
@Suite struct GestureRevisionTests {
    @Test func nextWordRevisesAnUnlikelyPrevious() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let model = try #require(ContextModel.bundled)
        // Geometry slightly preferred сайт; байна after it makes сайн far likelier.
        let previous = [GestureCandidate(word: "сайт", score: 1.0),
                        GestureCandidate(word: "сайн", score: 0.9)]
        let outcome = GestureContext.revise(
            previous: previous, committed: "сайт", context: [],
            current: [GestureCandidate(word: "байна", score: 1.0)],
            model: model, decoder: decoder
        )
        #expect(outcome.previousWord == "сайн")
        #expect(outcome.current.first?.word == "байна")
    }

    @Test func aLikelyPreviousIsKept() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let model = try #require(ContextModel.bundled)
        let previous = [GestureCandidate(word: "сайн", score: 1.0),
                        GestureCandidate(word: "сайт", score: 0.9)]
        let outcome = GestureContext.revise(
            previous: previous, committed: "Сайн", context: [],
            current: [GestureCandidate(word: "байна", score: 1.0)],
            model: model, decoder: decoder
        )
        #expect(outcome.previousWord == "Сайн", "unchanged, as committed")
    }

    @Test func theMarginHoldsBackCloseCalls() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let model = try #require(ContextModel.bundled)
        let previous = [GestureCandidate(word: "сайт", score: 1.0),
                        GestureCandidate(word: "сайн", score: 0.9)]
        let outcome = GestureContext.revise(
            previous: previous, committed: "сайт", context: [],
            current: [GestureCandidate(word: "байна", score: 1.0)],
            model: model, decoder: decoder, margin: 1_000
        )
        #expect(outcome.previousWord == "сайт")
    }

    @Test func withoutAModelNothingIsRevised() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let previous = [GestureCandidate(word: "сайт", score: 1.0),
                        GestureCandidate(word: "сайн", score: 0.9)]
        let current = [GestureCandidate(word: "байна", score: 1.0)]
        let outcome = GestureContext.revise(previous: previous, committed: "сайт", context: [],
                                            current: current, model: nil, decoder: decoder)
        #expect(outcome.previousWord == "сайт")
        #expect(outcome.current == current)
    }

    private func make(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        return (InputController(proxy: proxy, engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())), proxy)
    }

    private let candidates = [GestureCandidate(word: "сайт", score: 1.0),
                              GestureCandidate(word: "сайн", score: 0.9)]

    @Test func revisionRewritesThePreviousWordInPlace() throws {
        let (controller, proxy) = make("Тэр ")
        controller.applyGesture(candidates)
        #expect(proxy.buffer == "Тэр сайт")
        let previous = try #require(controller.revisableGesture)
        #expect(previous.word == "сайт")
        #expect(previous.context == ["тэр"])
        #expect(previous.candidates == candidates)
        var seen: (String, String)?
        controller.onGestureRevised = { seen = ($0, $1) }
        controller.reviseGesture(to: "сайн")
        #expect(proxy.buffer == "Тэр сайн")
        #expect(seen?.0 == "сайт" && seen?.1 == "сайн")
        controller.applyGesture([GestureCandidate(word: "байна", score: 1.0)])
        #expect(proxy.buffer == "Тэр сайн байна")
        #expect(controller.revisableGesture?.context == ["тэр", "сайн"],
                "the next swipe is ranked behind the revised word")
    }

    @Test func revisionKeepsCapitalisation() {
        let (controller, proxy) = make()
        controller.applyGesture(candidates)
        #expect(proxy.buffer == "Сайт")
        controller.reviseGesture(to: "сайн")
        #expect(proxy.buffer == "Сайн")
    }

    @Test func aRevisedWordStillDeletesWhole() {
        let (controller, proxy) = make("Тэр ")
        controller.applyGesture(candidates)
        controller.reviseGesture(to: "сайн")
        #expect(proxy.buffer == "Тэр сайн")
        controller.handle(.backspace)
        #expect(proxy.buffer == "Тэр ", "removed whole, as any swipe is")
    }

    @Test func anythingTouchingTheSwipeEndsItsRevisability() {
        let (typed, _) = make()
        typed.applyGesture(candidates)
        typed.handle(.input("а"))
        #expect(typed.revisableGesture == nil, "a typed letter")

        let (spaced, _) = make()
        spaced.applyGesture(candidates)
        spaced.handle(.space)
        #expect(spaced.revisableGesture == nil, "a space")

        let (deleted, _) = make()
        deleted.applyGesture(candidates)
        deleted.handle(.backspace)
        #expect(deleted.revisableGesture == nil, "a backspace")

        let (picked, proxy) = make()
        picked.applyGesture(candidates)
        picked.applySuggestion(Suggestion(text: "Сайн"))
        #expect(picked.revisableGesture == nil, "a bar pick")
        picked.reviseGesture(to: "сайт")
        #expect(proxy.buffer == "Сайн ", "nothing to revise once the user has chosen")
    }
}

/// The context a swipe is ranked against must include the word the previous
/// swipe just wrote, even though its space is still owed.
@Suite struct GesturePrecedingWordsTests {
    private func make(_ initial: String = "") -> (InputController, BufferTextProxy) {
        let proxy = BufferTextProxy()
        if !initial.isEmpty { proxy.insertText(initial) }
        return (InputController(proxy: proxy, engine: CorrectionEngine(lexicon: MemoryLexicon.bundledSeed())), proxy)
    }

    @Test func swipedWordCountsAsContextForTheNextSwipe() {
        let (controller, proxy) = make()
        controller.applyGesture([GestureCandidate(word: "сайн", score: 0)])
        #expect(proxy.buffer == "Сайн")
        #expect(controller.precedingWords == ["сайн"])
        controller.applyGesture([GestureCandidate(word: "байна", score: 0)])
        #expect(controller.precedingWords == ["сайн", "байна"])
    }

    @Test func typedCompositionIsNotContextBecauseTheSwipeReplacesIt() {
        let (controller, _) = make("сайн ")
        for letter in "ба" { controller.handle(.input(String(letter))) }
        #expect(controller.precedingWords == ["сайн"], "the half-typed word is what the swipe overwrites")
    }

    @Test func wordUnderTheCaretIsTreatedAsTheCompositionASwipeReplaces() {
        let (controller, _) = make("сайн байна")
        // Re-derived from the document: applyGesture overwrites it (same as
        // a typed composition), so it is not context for that swipe.
        #expect(controller.precedingWords == ["сайн"])
        controller.handle(.space)
        #expect(controller.precedingWords == ["сайн", "байна"], "finished by a space, it is context")
    }
}
