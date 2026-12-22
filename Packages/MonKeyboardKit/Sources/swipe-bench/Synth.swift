import Foundation
import MonKeyboardKit

// Synthetic strokes with a human-ish noise model, for experiments before
// (and alongside) real recordings. Everything here is a guess about how
// fingers move; the recordings are what validate or replace the guesses.
//
//   swipe-bench synth <out.jsonl> [--count N] [--seed S] [--dip PT] [--jitter PT]
//                                 [--land PT] [--words w1,w2,...]
//
// Words are drawn from the swipe vocabulary in proportion to frequency^0.6
// (flattened, so inflected forms appear often enough to matter), unless
// --words lists them explicitly. Geometry is iPhone portrait (393 pt).

struct Rng {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    /// Approximately normal, mean 0, sd 1.
    mutating func gaussian() -> Double {
        var sum = 0.0
        for _ in 0..<12 { sum += unit() }
        return sum - 6
    }
}

enum PhoneGeometry {
    static let width: CGFloat = 393
    static let inset: CGFloat = 7.5
    static let unit: CGFloat = (393 - 15) / 12
    static let rowHeight: CGFloat = 42
    static let rowGap: CGFloat = 12
    static let bar: CGFloat = 36
    static let rows = [Array("фцужэнгшүзке"), Array("йыбөахролдпю"), Array("ячёсмитьв")]
    static let keyCenters: [Character: CGPoint] = {
        var centers: [Character: CGPoint] = [:]
        for (r, row) in rows.enumerated() {
            let lead: CGFloat = r == 2 ? 1.5 : 0
            for (i, character) in row.enumerated() {
                centers[character] = CGPoint(
                    x: inset + (CGFloat(i) + lead) * unit + unit / 2,
                    y: bar + rowHeight * (CGFloat(r) + 0.5) + rowGap * CGFloat(r)
                )
            }
        }
        return centers
    }()
}

struct NoiseModel {
    /// Per-point jitter sd, points.
    var jitter: Double = 2.5
    /// Where the finger actually passes relative to a key centre, sd in points
    /// (people cut corners and rarely hit the middle).
    var landing: Double = 6
    /// Systematic downward bias of the touch point, points.
    var landingBiasY: Double = 3
    /// Loop size at a same-row reversal, points, sd around `dip`.
    var dip: Double = 18
    var dipSpread: Double = 8
    /// Arc length between samples, points (≈120 Hz at a typical speed).
    var step: Double = 3.5
}

func synthesize(word: String, model: NoiseModel, rng: inout Rng) -> GestureStroke? {
    let letters = GestureDecoder.collapse(word)
    var anchors: [CGPoint] = []
    for letter in letters {
        guard let centre = PhoneGeometry.keyCenters[letter] else { return nil }
        anchors.append(CGPoint(x: centre.x + rng.gaussian() * model.landing,
                               y: centre.y + rng.gaussian() * model.landing + model.landingBiasY))
    }
    guard anchors.count >= 2 else { return nil }

    var points: [CGPoint] = []
    var times: [TimeInterval] = []
    var t: TimeInterval = 0
    for i in 0..<(anchors.count - 1) {
        let a = anchors[i], b = anchors[i + 1]
        // A reversal: the next leg heads back the way this one came, on the
        // same row. Fingers loop rather than retrace; the loop bulges
        // perpendicular to the row, mostly downward (the hand is below).
        var bulge: Double = 0
        if i + 2 < anchors.count {
            let c = anchors[i + 2]
            let sameRow = abs(a.y - b.y) < 15 && abs(b.y - c.y) < 15
            let turnsBack = (b.x - a.x) * (c.x - b.x) < 0
            if sameRow, turnsBack {
                let size = max(0, model.dip + rng.gaussian() * model.dipSpread)
                bulge = rng.unit() < 0.8 ? size : -size
            }
        }
        let length = Double(hypot(b.x - a.x, b.y - a.y))
        let steps = max(Int(length / model.step), 2)
        for s in 0..<steps {
            let f = Double(s) / Double(steps)
            var p = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
            if bulge != 0 { p.y += bulge * sin(.pi * f) }
            p.x += rng.gaussian() * model.jitter
            p.y += rng.gaussian() * model.jitter
            points.append(p)
            t += 0.008 + rng.unit() * 0.004
            times.append(t)
        }
    }
    points.append(anchors[anchors.count - 1])
    times.append(t + 0.01)
    return GestureStroke(points: points, timestamps: times, keyCenters: PhoneGeometry.keyCenters,
                         keyWidth: PhoneGeometry.unit, keyHeight: PhoneGeometry.rowHeight)
}

func runSynth(_ arguments: [String]) {
    var output: String?
    var count = 2000
    var seed: UInt64 = 1
    var model = NoiseModel()
    var explicit: [String] = []
    var iterator = arguments.makeIterator()
    while let argument = iterator.next() {
        switch argument {
        case "--count": count = Int(iterator.next() ?? "") ?? count
        case "--seed": seed = UInt64(iterator.next() ?? "") ?? seed
        case "--dip": model.dip = Double(iterator.next() ?? "") ?? model.dip
        case "--jitter": model.jitter = Double(iterator.next() ?? "") ?? model.jitter
        case "--land": model.landing = Double(iterator.next() ?? "") ?? model.landing
        case "--words": explicit = (iterator.next() ?? "").split(separator: ",").map(String.init)
        default: output = argument
        }
    }
    guard let output else {
        print("usage: swipe-bench synth <out.jsonl> [--count N] [--seed S] [--dip PT] [--jitter PT] [--land PT] [--words a,b]")
        exit(2)
    }
    guard let entries = GestureDecoder.bundledEntries() else {
        FileHandle.standardError.write("swipe-words.tsv missing\n".data(using: .utf8)!)
        exit(1)
    }
    var rng = Rng(state: seed)
    var words: [String] = []
    if !explicit.isEmpty {
        for _ in 0..<max(1, count / explicit.count) { words += explicit }
    } else {
        // Frequency-flattened sampling over the vocabulary.
        let weights = entries.map { pow(Double(max($0.frequency, 1)), 0.6) }
        let total = weights.reduce(0, +)
        var cumulative: [Double] = []
        cumulative.reserveCapacity(weights.count)
        var running = 0.0
        for w in weights { running += w; cumulative.append(running) }
        for _ in 0..<count {
            let target = rng.unit() * total
            var low = 0, high = cumulative.count - 1
            while low < high {
                let mid = (low + high) / 2
                if cumulative[mid] < target { low = mid + 1 } else { high = mid }
            }
            words.append(entries[low].word)
        }
    }
    let decoder = GestureDecoder(entries: entries)
    let store = SwipeRecordingStore(directory: URL(fileURLWithPath: output).deletingLastPathComponent())
    let url = URL(fileURLWithPath: output)
    try? FileManager.default.removeItem(at: url)
    let sessionID = UUID()
    var written = 0
    for word in words {
        guard let stroke = synthesize(word: word, model: model, rng: &rng) else { continue }
        let candidates = decoder.decode(stroke, limit: 4)
        let sample = SwipeSample(sessionID: sessionID, label: word, source: .prompt,
                                 committed: candidates.first?.word ?? "", stroke: stroke,
                                 candidates: candidates, layoutWidth: Double(PhoneGeometry.width),
                                 build: "synthetic")
        // The store writes by session id; redirect to the requested file.
        if var line = try? JSONEncoder.synth.encode(sample) {
            line.append(0x0A)
            if let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd(); try? handle.write(contentsOf: line); try? handle.close()
            } else {
                try? line.write(to: url)
            }
            written += 1
        }
    }
    _ = store
    print("wrote \(written) synthetic samples to \(output) (jitter \(model.jitter), landing \(model.landing), dip \(model.dip))")
}

extension JSONEncoder {
    static let synth: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()
}
