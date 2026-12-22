import Foundation
import MonKeyboardKit

// Fit the decoder's weights on recorded strokes.
//
//   swipe-bench fit <dir> [--bulge B]
//
// Each stroke becomes a choice among its shortlist: a softmax over the
// weighted terms should put the label first (conditional logit). Reported
// top-1 is always held out, with folds split BY PROMPT SENTENCE — the owner
// swiped the same sentences on several builds, so splitting by session would
// leak a sentence's words into training.

struct FitExample {
    let prompt: String
    let rows: [[Double]]
    /// Index of the label in `rows`; nil when it never reached the shortlist.
    let label: Int?
}

enum FitFeature: Int, CaseIterable {
    case location, warped, shape, start, end, coverage, turns, visits, length, frequency, context
}

func fitExamples(files: [URL], decoder: GestureDecoder, model: ContextModel, depth: Int,
                 sources: Set<SwipeSample.LabelSource>) -> [FitExample] {
    var examples: [FitExample] = []
    var offset = TouchOffset()
    for replay in replaySessions(files: files, sources: sources) {
        var text: [(word: String, sentence: Int)] = []
        for step in replay.steps {
            if step.reswipe, !text.isEmpty { text.removeLast() }
            let context = Array(text.filter { $0.sentence == step.sentence }.suffix(2).map(\.word))
            let stroke = offset.correcting(step.sample.stroke)
            let list = decoder.decodeTerms(stroke, limit: depth)
            let rows = list.map { entry -> [Double] in
                let t = entry.terms
                var swap = 0.0
                if !context.isEmpty, let p = model.score(word: entry.candidate.word, context: context) {
                    swap = p * log(10.0) + log(806_832_999.0) - t.logFrequency
                }
                return [-t.location, -t.warped, -t.shape, -t.start, -t.end, -t.coverage, -t.turns,
                        -t.visits, -t.lengthRatio, t.logFrequency, swap]
            }
            examples.append(FitExample(prompt: replay.prompt, rows: rows,
                                       label: list.firstIndex { $0.candidate.word == step.sample.label }))
            let ranked = GestureContext.rerank(Array(list.prefix(GestureContext.depth).map(\.candidate)),
                                               context: context, model: model, decoder: decoder)
            guard let best = ranked.first else { continue }
            offset.learn(from: stroke, word: best.word)
            text.append((best.word, step.sentence))
        }
    }
    return examples
}

func fitTop1(_ examples: [FitExample], _ w: [Double]) -> Int {
    examples.reduce(0) { count, e in
        guard let label = e.label else { return count }
        let scores = e.rows.map { zip($0, w).reduce(0) { $0 + $1.0 * $1.1 } }
        let best = scores.indices.max { scores[$0] < scores[$1] }
        return count + (best == label ? 1 : 0)
    }
}

/// Batch gradient ascent with momentum (Adam), L2 pull towards `prior`;
/// features outside `active` stay at zero, all weights kept non-negative.
func fitWeights(_ examples: [FitExample], prior: [Double], active: Set<Int>,
                l2: Double = 0.002, steps: Int = 250) -> [Double] {
    let n = prior.count
    var w = prior.indices.map { active.contains($0) ? prior[$0] : 0 }
    var m = [Double](repeating: 0, count: n), v = m
    let usable = examples.filter { $0.label != nil }
    for step in 1...steps {
        var gradient = [Double](repeating: 0, count: n)
        for e in usable {
            let scores = e.rows.map { row -> Double in
                var s = 0.0
                for k in 0..<n { s += row[k] * w[k] }
                return s
            }
            let top = scores.max() ?? 0
            let p = scores.map { exp($0 - top) }
            let z = p.reduce(0, +)
            for k in 0..<n where active.contains(k) {
                var expected = 0.0
                for i in p.indices { expected += p[i] * e.rows[i][k] }
                gradient[k] += e.rows[e.label!][k] - expected / z
            }
        }
        for k in 0..<n where active.contains(k) {
            let g = gradient[k] / Double(usable.count) - l2 * (w[k] - prior[k])
            m[k] = 0.9 * m[k] + 0.1 * g
            v[k] = 0.99 * v[k] + 0.01 * g * g
            let rate = 0.08 * (1 - Double(step) / Double(steps + 1))
            w[k] = max(0, w[k] + rate * (m[k] / (1 - pow(0.9, Double(step)))) / (sqrt(v[k] / (1 - pow(0.99, Double(step)))) + 1e-8))
        }
    }
    return w
}

func runFit(_ arguments: [String]) {
    var arguments = arguments
    var bulge: Double?
    if let i = arguments.firstIndex(of: "--bulge"), i + 1 < arguments.count {
        bulge = Double(arguments[i + 1])
        arguments.removeSubrange(i...(i + 1))
    }
    let files = collectFiles(arguments)
    guard let entries = GestureDecoder.bundledEntries(), let model = ContextModel.bundled else { return }
    var weights = GestureDecoder.Weights.default
    if let bulge { weights.loopBulge = bulge }
    let decoder = GestureDecoder(entries: entries, weights: weights)
    let d = decoder.weights
    let current = [d.location, d.warped, d.shape, d.endpoint, d.endpoint, d.coverage, d.turns, d.visits, d.length,
                   d.frequency, GestureContext.defaultWeight]
    let examples = fitExamples(files: files, decoder: decoder, model: model, depth: 60, sources: [.prompt])
    let total = examples.count
    for depth in [1, 3, 8, 15, 30, 60] {
        let hit = examples.filter { ($0.label ?? 999) < depth }.count
        print(String(format: "decoder alone: label within top %2d: %.1f%%", depth, 100 * Double(hit) / Double(total)))
    }
    @Sendable func percent(_ n: Int) -> String { String(format: "%d/%d = %.1f%%", n, total, 100 * Double(n) / Double(total)) }
    print("current weights, reranked over 60: \(percent(fitTop1(examples, current)))")

    let prompts = Array(Set(examples.map(\.prompt))).sorted()
    let folds = 5
    let foldOf = Dictionary(uniqueKeysWithValues: prompts.enumerated().map { ($1, $0 % folds) })
    let all = Set(FitFeature.allCases.map(\.rawValue))
    func without(_ f: FitFeature...) -> Set<Int> { all.subtracting(f.map(\.rawValue)) }
    let variants: [(String, Set<Int>)] = [
        ("2026-09 terms", without(.warped, .visits, .length)),
        ("+ warped", without(.visits, .length)),
        ("+ warped, visits", without(.length)),
        ("warped, visits, length; no coverage or turns", without(.coverage, .turns)),
        ("  the same without shape", without(.coverage, .turns, .shape)),
        ("  the same without visits", without(.coverage, .turns, .visits)),
        ("everything", all),
    ]
    let lock = NSLock()
    nonisolated(unsafe) var lines = [String](repeating: "", count: variants.count)
    DispatchQueue.concurrentPerform(iterations: variants.count) { i in
        let (name, active) = variants[i]
        var heldOut = 0
        for fold in 0..<folds {
            let train = examples.filter { foldOf[$0.prompt] != fold }
            let test = examples.filter { foldOf[$0.prompt] == fold }
            heldOut += fitTop1(test, fitWeights(train, prior: current, active: active))
        }
        let w = fitWeights(examples, prior: current, active: active)
        let named = zip(FitFeature.allCases, w).map { "\($0) \(String(format: "%.2f", $1))" }.joined(separator: "  ")
        let line = "\(name): held-out \(percent(heldOut))   in-sample \(percent(fitTop1(examples, w)))\n      \(named)"
        lock.lock(); lines[i] = line; lock.unlock()
    }
    lines.forEach { print($0) }

    // End to end, still held out: each fold's sentences are typed by a
    // keyboard whose weights never saw them, with the touch offset, the
    // context rerank and post-correction all running.
    print("\nlive simulation, held out (rerank depth × revision margin):")
    let active = without(.coverage, .turns)
    let fitted = (0..<folds).map { fold in
        fitWeights(examples.filter { foldOf[$0.prompt] != fold }, prior: current, active: active)
    }
    let settings = [(8, 0.5), (8, 1.0), (8, 1.5), (15, 1.0), (30, 0.5), (30, 1.0), (30, 1.5), (30, 2.0)]
    let jobs = settings.count * folds
    nonisolated(unsafe) var results = [PostCorrectionResult?](repeating: nil, count: jobs)
    DispatchQueue.concurrentPerform(iterations: jobs) { job in
        let (depth, margin) = settings[job / folds], fold = job % folds
        let w = fitted[fold]
        func at(_ f: FitFeature) -> Double { w[f.rawValue] }
        let decoder = GestureDecoder(entries: entries, weights: .init(
            shape: at(.shape), location: at(.location), frequency: at(.frequency),
            endpoint: (at(.start) + at(.end)) / 2, coverage: 0, turns: 0, loopBulge: d.loopBulge,
            warped: at(.warped), visits: at(.visits), length: at(.length)))
        let r = simulatePostCorrection(files: files, decoder: decoder, model: model, sources: [.prompt],
                                       revise: true, breadth: GestureContext.revisionBreadth, margin: margin,
                                       weight: at(.context), adaptRate: TouchOffset.learningRate,
                                       depth: depth, scoring: { foldOf[$0] == fold })
        lock.lock(); results[job] = r; lock.unlock()
    }
    for (i, setting) in settings.enumerated() {
        let parts = results[(i * folds)..<((i + 1) * folds)].compactMap { $0 }
        let correct = parts.reduce(0) { $0 + $1.correct }, revisions = parts.flatMap(\.revisions)
        print("  depth \(setting.0) margin \(setting.1): \(percent(correct))   revisions \(revisions.count) "
              + "(fixed \(revisions.filter { $0.after == $0.label }.count), broken \(revisions.filter { $0.before == $0.label }.count))")
    }
}
