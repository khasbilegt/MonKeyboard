import Foundation
import MonKeyboardKit

// swipe-bench — replay recorded swipes through the gesture decoder.
//
//   swift run -c release swipe-bench <dir-or-.jsonl files>... [options]
//   swift run -c release swipe-bench merge <corpus-dir> <shared .zip or dir>...
//
// `merge` adds the app's shared bundles to a corpus folder. Bundles overlap;
// a swipe already in the corpus is not added again.
//
// Options:
//   --sources prompt,picked      label sources to include (default: prompt,picked)
//   --weights S,L,F,E[,C,T,B[,W,V,N]]
//                                shape, location, frequency, endpoint, coverage, turns, bulge,
//                                warped, visits, length (default: shipping)
//   --grid                       coarse grid over location/frequency/endpoint, best top-1 first
//   --misses [N]                 print the first N misses (default 40)
//   --words                      per-label tally: how often each word was missed
//   --post                       replay with post-correction (a swipe may revise the previous one)
//   --post-grid                  post-correction over breadth × margin
//   --post-breadth N / --post-margin M
//   --depth N                    candidates handed to the context rerank
//   --adapt [rate]               also replay with a learned touch offset (sessions in recording order)
//   --teach                      with --adapt: also correct every miss and learn from it (SwipeMemory)
//   --vocabulary FILE            decode against another word list (word, tab, count)
//
// Always build with -c release: the decoder is ~50x slower in debug and the
// grid multiplies that.

struct Options {
    var paths: [String] = []
    var sources: Set<SwipeSample.LabelSource> = [.prompt, .picked]
    var weights = GestureDecoder.Weights.default
    var grid = false
    var grid2 = false
    var misses: Int? = nil
    var words = false
    var explain = false
    /// Weight on the trigram's log-probability when reranking with context;
    /// 0 = off. The unigram prior is swapped for the trigram exactly as the
    /// correction engine does it (ln N puts both on one scale).
    var context: Double = 0
    var contextDepth = GestureContext.depth
    /// Where previous words come from: the prompt (what was meant) or the
    /// preceding samples' committed words (what the keyboard actually wrote,
    /// which is what the live rerank sees).
    var typedContext = false
    /// Replay with post-correction: a swipe may rewrite the swipe before it.
    var post = false
    var postGrid = false
    var postBreadth = GestureContext.revisionBreadth
    var postMargin = GestureContext.revisionMargin
    /// Learn a touch offset while replaying (rate; nil = off). Implies --post.
    var adapt: Double?
    /// With `adapt`: correct every miss and let `SwipeMemory` learn from it.
    var teach = false
    /// Decode against this word list (word, tab, count) instead of the
    /// shipped one, to judge a different vocabulary before shipping it.
    var vocabulary: String?
}

func parse(_ arguments: [String]) -> Options {
    var options = Options()
    var remaining = Array(arguments.dropFirst())
    let iterator = AnyIterator { remaining.isEmpty ? nil : remaining.removeFirst() }
    while let argument = iterator.next() {
        switch argument {
        case "--sources":
            let raw = iterator.next() ?? ""
            options.sources = Set(raw.split(separator: ",").compactMap {
                SwipeSample.LabelSource(rawValue: String($0))
            })
        case "--weights":
            let parts = (iterator.next() ?? "").split(separator: ",").compactMap { Double($0) }
            if parts.count == 4 || (7...10).contains(parts.count) {
                options.weights = .init(shape: parts[0], location: parts[1],
                                        frequency: parts[2], endpoint: parts[3],
                                        coverage: parts.count > 4 ? parts[4] : 0,
                                        turns: parts.count > 5 ? parts[5] : 0,
                                        loopBulge: parts.count > 6 ? parts[6] : 0,
                                        warped: parts.count > 7 ? parts[7] : 0,
                                        visits: parts.count > 8 ? parts[8] : 0,
                                        length: parts.count > 9 ? parts[9] : 0)
            } else {
                FileHandle.standardError.write("--weights needs S,L,F,E[,C,T,B[,W,V,N]]\n".data(using: .utf8)!)
                exit(2)
            }
        case "--grid2": options.grid2 = true
        case "--grid": options.grid = true
        case "--misses":
            options.misses = 40
            // optional count
            if let n = remaining.first.flatMap({ Int($0) }) { options.misses = n; remaining.removeFirst() }
        case "--words": options.words = true
        case "--explain": options.explain = true
        case "--context":
            options.context = Double(iterator.next() ?? "") ?? GestureContext.defaultWeight
        case "--depth": options.contextDepth = Int(iterator.next() ?? "") ?? options.contextDepth
        case "--typed-context": options.typedContext = true
        case "--post": options.post = true
        case "--adapt":
            options.post = true
            options.adapt = TouchOffset.learningRate
            if let rate = remaining.first.flatMap({ Double($0) }) { options.adapt = rate; remaining.removeFirst() }
        case "--teach": options.teach = true
        case "--vocabulary": options.vocabulary = iterator.next()
        case "--post-grid": options.post = true; options.postGrid = true
        case "--post-breadth": options.postBreadth = Int(iterator.next() ?? "") ?? options.postBreadth
        case "--post-margin": options.postMargin = Double(iterator.next() ?? "") ?? options.postMargin
        default: options.paths.append(argument)
        }
    }
    return options
}

func collectFiles(_ paths: [String]) -> [URL] {
    var urls: [URL] = []
    for path in paths {
        let url = URL(fileURLWithPath: path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            FileHandle.standardError.write("no such file: \(path)\n".data(using: .utf8)!)
            continue
        }
        if isDirectory.boolValue {
            let contents = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
            urls += contents.filter { $0.pathExtension == "jsonl" }.sorted { $0.path < $1.path }
        } else {
            urls.append(url)
        }
    }
    return urls
}

func format(_ value: Double, _ digits: Int = 1) -> String {
    String(format: "%.\(digits)f", value)
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "merge" {
    runMerge(Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "synth" {
    runSynth(Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "fit" {
    runFit(Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}

if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "typing" {
    runTyping()
    exit(0)
}
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "typos" {
    runTypos(dump: CommandLine.arguments.contains("--dump"))
    exit(0)
}

if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "predict" {
    runPredict(paths: CommandLine.arguments.dropFirst(2).filter { !$0.hasPrefix("--") },
               dump: CommandLine.arguments.contains("--dump"), formsOnly: CommandLine.arguments.contains("--forms"))
    exit(0)
}
if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "split" {
    runSplit(paths: CommandLine.arguments.dropFirst(2).filter { !$0.hasPrefix("--") },
             dump: CommandLine.arguments.contains("--dump"))
    exit(0)
}
if CommandLine.arguments.count > 1, CommandLine.arguments[1] == "runons" {
    runRunOns(minimumRatio: CommandLine.arguments.dropFirst(2).first.flatMap { Double($0) } ?? 50)
    exit(0)
}

let options = parse(CommandLine.arguments)
guard !options.paths.isEmpty else {
    print("usage: swipe-bench <dir-or-.jsonl files>... [--sources a,b] [--weights S,L,F,E] [--grid] [--misses [N]] [--words]")
    exit(2)
}

let files = collectFiles(options.paths)
var samples = files.flatMap { SwipeRecordingStore.loadSamples(from: $0) }
let before = samples.count
samples = samples.filter { options.sources.contains($0.source) }
print("files: \(files.count)   samples: \(before)   after source filter (\(options.sources.map(\.rawValue).sorted().joined(separator: ","))): \(samples.count)")
guard !samples.isEmpty else { exit(0) }

func vocabulary(at path: String) -> [(word: String, frequency: Int)]? {
    (try? String(contentsOfFile: path, encoding: .utf8))?.split(separator: "\n").compactMap { line in
        let parts = line.split(separator: "\t")
        guard parts.count >= 2, let frequency = Int(parts[1]) else { return nil }
        return (String(parts[0]), frequency)
    }
}

guard let entries = options.vocabulary.map(vocabulary(at:)) ?? GestureDecoder.bundledEntries() else {
    FileHandle.standardError.write("swipe-words.tsv not found in SharedData\n".data(using: .utf8)!)
    exit(1)
}

// Recorded verdict: what the keyboard actually did at the time, whatever
// decoder build it ran.
let recordedTop1 = samples.filter(\.wasCorrect).count
let recordedTop3 = samples.filter { ($0.recordedRank ?? 99) <= 3 }.count
print("as recorded on device:  top-1 \(recordedTop1)/\(samples.count) = \(format(Double(recordedTop1) / Double(samples.count) * 100))%   top-3 \(recordedTop3)/\(samples.count)")

let decoder = GestureDecoder(entries: entries, weights: options.weights)
let report = GestureReplay.run(samples, decoder: decoder)
print("replayed, weights S=\(options.weights.shape) L=\(options.weights.location) F=\(options.weights.frequency) E=\(options.weights.endpoint) C=\(options.weights.coverage) T=\(options.weights.turns) B=\(options.weights.loopBulge) W=\(options.weights.warped) V=\(options.weights.visits) N=\(options.weights.length):")
print(report.summary)

if options.post {
    runPostCorrection(files: files, decoder: decoder, options: options)
}

if options.context > 0 {
    // Previous words come from the session's prompt: labels are matched in
    // order against the prompt's words (a re-swipe repeats a word, so the
    // cursor only moves forward), and a sentence boundary in the prompt
    // resets the context, as the keyboard's own context extraction does.
    guard let model = ContextModel.bundled else {
        FileHandle.standardError.write("context.klm not found\n".data(using: .utf8)!); exit(1)
    }
    let sessionDecoder = JSONDecoder(); sessionDecoder.dateDecodingStrategy = .secondsSince1970
    var contexts: [UUID: [String]] = [:] // sample id → preceding words
    for file in files {
        let sessionURL = file.deletingPathExtension().appendingPathExtension("json")
        guard let data = try? Data(contentsOf: sessionURL),
              let session = try? sessionDecoder.decode(SwipeSession.self, from: data) else { continue }
        // (word, sentence index) in prompt order
        var tagged: [(String, Int)] = []
        var sentence = 0
        for token in session.prompt.split(whereSeparator: { $0.isWhitespace || $0.isNewline }) {
            let word = SwipeSession.normalize(String(token))
            if !word.isEmpty { tagged.append((word, sentence)) }
            if let last = token.last, ".!?…".contains(last) { sentence += 1 }
        }
        var cursor = 0
        var typed: [(String, Int)] = [] // (committed word, sentence) — what the keyboard wrote
        var previousLabel = ""
        for sample in SwipeRecordingStore.loadSamples(from: file) {
            if let next = tagged[cursor...].firstIndex(where: { $0.0 == sample.label }) { cursor = next }
            let here = tagged[cursor].1
            var previous: [String] = []
            if options.typedContext {
                previous = typed.filter { $0.1 == here }.suffix(2).map(\.0)
            } else {
                var i = cursor - 1
                while i >= 0, previous.count < 2, tagged[i].1 == here { previous.insert(tagged[i].0, at: 0); i -= 1 }
            }
            contexts[sample.id] = previous
            // A re-swipe of the same word replaces what the last one wrote
            // (the owner deletes and swipes again); otherwise it is the next word.
            let written = SwipeSession.normalize(sample.committed)
            if sample.label == previousLabel, !typed.isEmpty {
                typed[typed.count - 1] = (written, here)
            } else {
                typed.append((written, here))
            }
            previousLabel = sample.label
        }
    }
    let lnCorpus = log(807_000_000.0)
    var top1 = 0, top3 = 0, scored = 0, absent = 0
    var flips: [(String, String, String)] = [] // label, before, after
    for outcome in report.outcomes where !outcome.outOfVocabulary {
        scored += 1
        let previous = contexts[outcome.sample.id] ?? []
        let candidates = decoder.decode(outcome.sample.stroke, limit: options.contextDepth)
        var rescored: [(String, Double)] = []
        for candidate in candidates {
            var score = candidate.score
            if !previous.isEmpty, let lnFrequency = decoder.logFrequency(of: candidate.word),
               let logProbability = model.score(word: candidate.word, context: previous) {
                score += options.context * ((logProbability * log(10.0) + lnCorpus) - lnFrequency)
            }
            rescored.append((candidate.word, score))
        }
        rescored.sort { $0.1 > $1.1 }
        let rank = rescored.firstIndex { $0.0.lowercased() == outcome.sample.label }.map { $0 + 1 }
        if rank == 1 { top1 += 1 }
        if let rank, rank <= 3 { top3 += 1 }
        if rank == nil { absent += 1 }
        let before = outcome.candidates.first?.word ?? "—"
        let after = rescored.first?.0 ?? "—"
        if before != after { flips.append((outcome.sample.label, before, after)) }
    }
    print(String(format: "\nwith context rerank (%@, λ=%.2f, depth %d): top-1 %d/%d = %.1f%%   top-3 %d/%d = %.1f%%   label absent from depth: %d",
                 (options.typedContext ? "typed context" : "prompt context") as NSString, options.context, options.contextDepth, top1, scored, Double(top1) / Double(scoreable(scored)) * 100,
                 top3, scored, Double(top3) / Double(scoreable(scored)) * 100, absent))
    let gained = flips.filter { $0.2 == $0.0 }.count, lost = flips.filter { $0.1 == $0.0 }.count
    print("  flips: \(flips.count)  fixed: \(gained)  broken: \(lost)")
    for (label, before, after) in flips.prefix(30) {
        print("    \(label.padding(toLength: 14, withPad: " ", startingAt: 0)) \(before) → \(after)\(after == label ? "  ✓" : before == label ? "  ✗" : "")")
    }
}

func scoreable(_ n: Int) -> Int { max(n, 1) }

if let limit = options.misses {
    print("\nmisses (label ← what won; rank of label):")
    for outcome in report.misses.prefix(limit) {
        let winners = outcome.candidates.prefix(3).map(\.word).joined(separator: " ")
        let rank = outcome.rank.map(String.init) ?? "—"
        print("  \(outcome.sample.label.padding(toLength: 16, withPad: " ", startingAt: 0)) ← \(winners)   rank \(rank)   [\(outcome.sample.source.rawValue)]")
    }
    let oov = report.outcomes.filter(\.outOfVocabulary)
    if !oov.isEmpty {
        print("\nout of vocabulary (\(oov.count)): " + Set(oov.map(\.sample.label)).sorted().joined(separator: " "))
    }
}

if options.explain {
    // For each miss: the label's terms next to the winner's, so the channel
    // that sank the right word is visible. Columns are the raw distances
    // (key widths / normalised units) and ln frequency.
    print("\nmiss diagnosis — label vs winner: loc / shape / ends / lnF / lenRatio  [gates]")
    var sunkBy: [String: Int] = [:]
    for outcome in report.misses {
        guard let winner = outcome.candidates.first,
              let label = decoder.explain(outcome.sample.label, for: outcome.sample.stroke),
              let best = decoder.explain(winner.word, for: outcome.sample.stroke) else { continue }
        func row(_ e: GestureDecoder.Explanation) -> String {
            String(format: "%-14@ loc %.2f  shp %.3f  end %.2f  lnF %5.1f  len %.2f  [%@%@]",
                   e.word as NSString, e.location, e.shape, e.endpoints, e.logFrequency, e.lengthRatio,
                   e.passesEndpointFilter ? "" : "ENDS ", e.passesLengthGate ? "" : "LEN ")
        }
        // Which single term explains the loss (largest weighted gap in the winner's favour)?
        let gaps: [(String, Double)] = [
            ("location", options.weights.location * (label.location - best.location)),
            ("shape", options.weights.shape * (label.shape - best.shape)),
            ("endpoints", options.weights.endpoint * (label.endpoints - best.endpoints)),
            ("frequency", options.weights.frequency * (best.logFrequency - label.logFrequency)),
        ]
        let culprit = gaps.max { $0.1 < $1.1 }!.0
        sunkBy[culprit, default: 0] += 1
        print("  " + row(label) + "   ← " + culprit)
        print("  " + row(best))
    }
    print("\nmisses by dominant term: " + sunkBy.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
}

if options.words {
    var tally: [String: (seen: Int, missed: Int)] = [:]
    for outcome in report.outcomes where !outcome.outOfVocabulary {
        var entry = tally[outcome.sample.label] ?? (0, 0)
        entry.seen += 1
        if outcome.rank != 1 { entry.missed += 1 }
        tally[outcome.sample.label] = entry
    }
    print("\nper word (missed/seen), worst first:")
    for (word, counts) in tally.sorted(by: { ($0.value.missed, $0.value.seen) > ($1.value.missed, $1.value.seen) }).prefix(40)
    where counts.missed > 0 {
        print("  \(word.padding(toLength: 16, withPad: " ", startingAt: 0)) \(counts.missed)/\(counts.seen)")
    }
}

if options.grid {
    print("\ngrid search (shape fixed at 1.0):")
    var results: [(GestureDecoder.Weights, GestureReplay.Report)] = []
    for location in [1.5, 2.0, 2.99, 4.0, 5.0] {
        for frequency in [0.1, 0.2, 0.3, 0.4, 0.5] {
            for endpoint in [0.8, 1.6, 2.4, 3.2] {
                var weights = options.weights
                weights.shape = 1.0
                weights.location = location
                weights.frequency = frequency
                weights.endpoint = endpoint
                let candidate = GestureDecoder(entries: entries, weights: weights)
                results.append((weights, GestureReplay.run(samples, decoder: candidate, limit: 3)))
            }
        }
    }
    results.sort { ($0.1.top1, $0.1.meanReciprocalRank) > ($1.1.top1, $1.1.meanReciprocalRank) }
    print("  L      F      E      top-1        top-3        MRR")
    for (weights, result) in results.prefix(12) {
        print("  \(format(weights.location, 2))   \(format(weights.frequency, 2))   \(format(weights.endpoint, 2))   "
              + "\(result.top1)/\(result.scoreable) \(format(result.top1Rate * 100))%   "
              + "\(result.top3)/\(result.scoreable) \(format(result.top3Rate * 100))%   \(format(result.meanReciprocalRank, 3))")
    }
    let d = GestureDecoder.Weights.default
    print("  (shipping: L=\(d.location) F=\(d.frequency) E=\(d.endpoint) C=\(d.coverage) T=\(d.turns) B=\(d.loopBulge) → this run's top-1 \(report.top1)/\(report.scoreable))")
}

if options.grid2 {
    // Structural terms on top of the given base weights.
    print("\ngrid over coverage / turns / loopBulge (base S=\(options.weights.shape) L=\(options.weights.location) F=\(options.weights.frequency) E=\(options.weights.endpoint)):")
    var results: [(GestureDecoder.Weights, GestureReplay.Report)] = []
    for coverage in [0.0, 0.5, 1.0, 2.0] {
        for turns in [0.0, 0.5, 1.0, 2.0] {
            for bulge in [0.0, 0.25, 0.5] {
                var weights = options.weights
                weights.coverage = coverage
                weights.turns = turns
                weights.loopBulge = bulge
                let candidate = GestureDecoder(entries: entries, weights: weights)
                results.append((weights, GestureReplay.run(samples, decoder: candidate, limit: 3)))
            }
        }
    }
    results.sort { ($0.1.top1, $0.1.meanReciprocalRank) > ($1.1.top1, $1.1.meanReciprocalRank) }
    print("  C      T      B      top-1        top-3        MRR     ms")
    for (weights, result) in results.prefix(12) {
        print("  \(format(weights.coverage, 2))   \(format(weights.turns, 2))   \(format(weights.loopBulge, 2))   "
              + "\(result.top1)/\(result.scoreable) \(format(result.top1Rate * 100))%   "
              + "\(result.top3)/\(result.scoreable) \(format(result.top3Rate * 100))%   \(format(result.meanReciprocalRank, 3))   \(format(result.meanDecodeMilliseconds, 2))")
    }
    if let baseline = results.first(where: { $0.0.coverage == 0 && $0.0.turns == 0 && $0.0.loopBulge == 0 }) {
        print("  (no structural terms: top-1 \(baseline.1.top1)/\(baseline.1.scoreable))")
    }
}
