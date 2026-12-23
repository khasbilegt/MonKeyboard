import Foundation
import MonKeyboardKit

// Post-correction replay: each session is re-typed in order the way the
// keyboard would type it — every swipe ranked against the words the
// simulation itself wrote before it — and, with revision on, every swipe
// that directly follows another swipe in the same sentence may rewrite that
// previous word (GestureContext.revise). A re-swipe of the same label stands
// for the owner deleting the previous attempt: it replaces that word and,
// like the keyboard after a whole-word delete, has no previous swipe to
// revise.
//
// Scored per stroke on the word the stroke finally left in the text, so a
// revision's fixes and breakages both count.

struct PostCorrectionResult {
    var correct = 0
    var total = 0
    var revisions: [(label: String, before: String, after: String)] = []
    var finalOffset = TouchOffset()
    /// Strokes that left another word than the one meant, in order.
    var misses: [(stroke: Int, label: String, word: String)] = []
    /// With `teach`: strokes whose written word a lesson changed, and to what
    /// effect.
    var lessonsFixed = 0, lessonsBroke = 0
    /// Label among the three words the bar and text show.
    var shown = 0
}

func simulatePostCorrection(files: [URL], decoder: GestureDecoder, model: ContextModel,
                            sources: Set<SwipeSample.LabelSource>, revise: Bool,
                            breadth: Int, margin: Double,
                            weight: Double = GestureContext.defaultWeight,
                            adaptRate: Double? = nil,
                            teach: Bool = false,
                            depth: Int = GestureContext.depth,
                            scoring: (String) -> Bool = { _ in true }) -> PostCorrectionResult {
    var result = PostCorrectionResult()
    let sessionDecoder = JSONDecoder(); sessionDecoder.dateDecodingStrategy = .secondsSince1970
    // One person typing: sessions in the order they were recorded, with the
    // touch offset (when adapting) carried from one to the next.
    let sessions: [(URL, SwipeSession)] = files.compactMap { file in
        let sessionURL = file.deletingPathExtension().appendingPathExtension("json")
        guard let data = try? Data(contentsOf: sessionURL),
              let session = try? sessionDecoder.decode(SwipeSession.self, from: data) else { return nil }
        return (file, session)
    }.sorted { $0.1.startedAt < $1.1.startedAt }
    var offset = TouchOffset()
    var memory = SwipeMemory()
    for (file, session) in sessions {
        var tagged: [(String, Int)] = []
        var sentence = 0
        for token in session.prompt.split(whereSeparator: { $0.isWhitespace || $0.isNewline }) {
            let word = SwipeSession.normalize(String(token))
            if !word.isEmpty { tagged.append((word, sentence)) }
            if let last = token.last, ".!?…".contains(last) { sentence += 1 }
        }
        guard !tagged.isEmpty else { continue }

        struct Entry {
            var word: String
            let label: String
            let sentence: Int
            let ranked: [GestureCandidate]
            let context: [String]
        }
        var entries: [Entry] = []   // every stroke, for scoring
        var text: [Int] = []        // indices of entries still in the text
        var revisable = false       // the last text word is a swipe nothing has touched
        var cursor = 0
        var previousLabel = ""
        for sample in SwipeRecordingStore.loadSamples(from: file) where sources.contains(sample.source) {
            if let next = tagged[cursor...].firstIndex(where: { $0.0 == sample.label }) { cursor = next }
            let here = tagged[cursor].1
            let reswipe = sample.label == previousLabel && !text.isEmpty
            if reswipe { text.removeLast(); revisable = false }
            previousLabel = sample.label

            let context = Array(text.map { entries[$0] }.filter { $0.sentence == here }.suffix(2).map(\.word))
            let stroke = adaptRate == nil ? sample.stroke : offset.correcting(sample.stroke)
            let raw = decoder.decode(stroke, limit: depth)
            var ranked = GestureContext.rerank(raw, context: context, model: model,
                                               decoder: decoder, weight: weight)
            if revise, revisable, let last = text.last, entries[last].sentence == here {
                let previous = entries[last]
                let outcome = GestureContext.revise(
                    previous: previous.ranked, committed: previous.word, context: previous.context,
                    current: raw, model: model, decoder: decoder, weight: weight,
                    breadth: breadth, margin: margin
                )
                if outcome.previousWord != previous.word {
                    if scoring(session.prompt) { result.revisions.append((previous.label, previous.word, outcome.previousWord)) }
                    entries[last].word = outcome.previousWord
                }
                ranked = outcome.current
            }
            let untaught = ranked.first?.word
            if teach { ranked = memory.adjusting(ranked, for: stroke) }
            guard let best = ranked.first else { revisable = false; continue }
            if ranked.prefix(4).contains(where: { $0.word == sample.label }) { result.shown += 1 }
            if teach {
                // The owner corrects every wrong word, as they would with the
                // bar or the button beside it.
                if best.word != untaught {
                    if best.word == sample.label { result.lessonsFixed += 1 }
                    if untaught == sample.label { result.lessonsBroke += 1 }
                }
                if best.word != sample.label {
                    memory.unlearn(stroke, as: best.word)
                    memory.learn(stroke, as: sample.label)
                }
            }
            if let rate = adaptRate { offset.learn(from: stroke, word: best.word, rate: rate) }
            entries.append(Entry(word: best.word, label: sample.label, sentence: here,
                                 ranked: ranked, context: context))
            text.append(entries.count - 1)
            revisable = true
        }
        guard scoring(session.prompt) else { continue }
        result.misses += entries.enumerated().filter { $0.element.word != $0.element.label }
            .map { (result.total + $0.offset, $0.element.label, $0.element.word) }
        result.total += entries.count
        result.correct += entries.filter { $0.word == $0.label }.count
    }
    result.finalOffset = offset
    return result
}

func runPostCorrection(files: [URL], decoder: GestureDecoder, options: Options) {
    guard let model = ContextModel.bundled else {
        FileHandle.standardError.write("context.klm not found\n".data(using: .utf8)!); exit(1)
    }
    func line(_ name: String, _ r: PostCorrectionResult) -> String {
        let fixed = r.revisions.filter { $0.after == $0.label }.count
        let broken = r.revisions.filter { $0.before == $0.label }.count
        return String(format: "%@ top-1 %d/%d = %.1f%%   revisions %d (fixed %d, broken %d)",
                      name as NSString, r.correct, r.total,
                      Double(r.correct) / Double(max(r.total, 1)) * 100,
                      r.revisions.count, fixed, broken)
    }
    let base = simulatePostCorrection(files: files, decoder: decoder, model: model,
                                      sources: options.sources, revise: false,
                                      breadth: 0, margin: 0, depth: options.contextDepth)
    print("\npost-correction replay (simulated text as context)")
    print(line("  off:                     ", base))
    if options.postGrid {
        for breadth in [2, 3, 4, 6, 8] {
            for margin in [0.0, 0.5, 1.0, 1.5, 2.0, 3.0] {
                let r = simulatePostCorrection(files: files, decoder: decoder, model: model,
                                               sources: options.sources, revise: true,
                                               breadth: breadth, margin: margin,
                                               depth: options.contextDepth)
                print(line(String(format: "  breadth %d margin %.1f: ", breadth, margin), r))
            }
        }
        return
    }
    let r = simulatePostCorrection(files: files, decoder: decoder, model: model,
                                   sources: options.sources, revise: true,
                                   breadth: options.postBreadth, margin: options.postMargin,
                                   depth: options.contextDepth)
    print(line(String(format: "  on (breadth %d margin %.1f):", options.postBreadth, options.postMargin), r))
    if let rate = options.adapt {
        let adapted = simulatePostCorrection(files: files, decoder: decoder, model: model,
                                             sources: options.sources, revise: true,
                                             breadth: options.postBreadth, margin: options.postMargin,
                                             adaptRate: rate, depth: options.contextDepth)
        print(line(String(format: "  on + touch offset (%.2f): ", rate), adapted)
              + String(format: "   final offset dx %+.2f dy %+.2f", adapted.finalOffset.dx, adapted.finalOffset.dy))
        if options.teach {
            let taught = simulatePostCorrection(files: files, decoder: decoder, model: model,
                                                sources: options.sources, revise: true,
                                                breadth: options.postBreadth, margin: options.postMargin,
                                                adaptRate: rate, teach: true, depth: options.contextDepth)
            print(line("  + every miss corrected:  ", taught)
                  + "   lessons fixed \(taught.lessonsFixed), broke \(taught.lessonsBroke)"
                  + "   written or offered \(taught.shown) (without \(adapted.shown))")
        }
        if options.misses != nil {
            // One line per stroke, numbered, so two runs can be diffed.
            for miss in adapted.misses { print("    #\(miss.stroke) \(miss.label) → \(miss.word)") }
        }
        return
    }
    for revision in r.revisions.prefix(60) {
        let mark = revision.after == revision.label ? "  ✓" : revision.before == revision.label ? "  ✗" : ""
        print("    \(revision.label.padding(toLength: 14, withPad: " ", startingAt: 0)) \(revision.before) → \(revision.after)\(mark)")
    }
}

/// One recorded session as the keyboard would meet it: strokes in order,
/// each with the prompt sentence it belongs to and whether it repeats the
/// stroke before it (the owner deleted that word and swiped again).
struct ReplaySession {
    struct Step { let sample: SwipeSample; let sentence: Int; let reswipe: Bool }
    let prompt: String
    let steps: [Step]
}

/// Every session in `files`, in the order they were recorded.
func replaySessions(files: [URL], sources: Set<SwipeSample.LabelSource>) -> [ReplaySession] {
    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
    let sessions: [(URL, SwipeSession)] = files.compactMap { file in
        let url = file.deletingPathExtension().appendingPathExtension("json")
        guard let data = try? Data(contentsOf: url),
              let session = try? decoder.decode(SwipeSession.self, from: data) else { return nil }
        return (file, session)
    }.sorted { $0.1.startedAt < $1.1.startedAt }
    return sessions.compactMap { file, session in
        var tagged: [(String, Int)] = []
        var sentence = 0
        for token in session.prompt.split(whereSeparator: { $0.isWhitespace || $0.isNewline }) {
            let word = SwipeSession.normalize(String(token))
            if !word.isEmpty { tagged.append((word, sentence)) }
            if let last = token.last, ".!?…".contains(last) { sentence += 1 }
        }
        guard !tagged.isEmpty else { return nil }
        var cursor = 0
        var previous = ""
        let steps = SwipeRecordingStore.loadSamples(from: file).filter { sources.contains($0.source) }
            .map { sample -> ReplaySession.Step in
                if let next = tagged[cursor...].firstIndex(where: { $0.0 == sample.label }) { cursor = next }
                defer { previous = sample.label }
                return .init(sample: sample, sentence: tagged[cursor].1, reswipe: sample.label == previous)
            }
        return ReplaySession(prompt: session.prompt, steps: steps)
    }
}
