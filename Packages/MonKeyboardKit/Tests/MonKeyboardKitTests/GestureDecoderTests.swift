import CoreGraphics
import Foundation
import Testing
@testable import MonKeyboardKit

/// Swipe decoding over synthetic strokes. Real human traces are a later phase
/// (docs/SWIPE.md); these fix the geometry and the ranking so the device round
/// is about *feel* rather than about whether the maths works.
@Suite struct GestureDecoderTests {

    // Layout geometry mirroring MongolianLayout at iPhone width: 12/12/9
    // letter rows, the bottom row inset by a 1.5-unit shift key.
    private static let unit: CGFloat = 32
    private static let rowHeight: CGFloat = 54
    private static let rows = [
        Array("фцужэнгшүзке"),
        Array("йыбөахролдпю"),
        Array("ячёсмитьв"),
    ]

    private static let keyCenters: [Character: CGPoint] = {
        var centers: [Character: CGPoint] = [:]
        for (r, row) in rows.enumerated() {
            let lead: CGFloat = r == 2 ? 1.5 : 0
            for (i, character) in row.enumerated() {
                centers[character] = CGPoint(
                    x: (CGFloat(i) + lead) * unit + unit / 2,
                    y: rowHeight * (CGFloat(r) + 0.5)
                )
            }
        }
        return centers
    }()

    /// A finger path through a word's key centres, sampled densely enough to
    /// look like real touch input, with optional per-sample jitter.
    private func stroke(for word: String, jitter: CGFloat = 0,
                        seed: UInt64 = 42) -> GestureStroke {
        var generator = SplitMix64(seed: seed)
        var points: [CGPoint] = []
        let centers = word.compactMap { Self.keyCenters[$0] }
        for (a, b) in zip(centers, centers.dropFirst()) {
            let steps = max(Int(a.distance(to: b) / 3), 1)
            for step in 0..<steps {
                let t = CGFloat(step) / CGFloat(steps)
                var point = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                if jitter > 0 {
                    point.x += (generator.unit() * 2 - 1) * jitter
                    point.y += (generator.unit() * 2 - 1) * jitter
                }
                points.append(point)
            }
        }
        if let last = centers.last { points.append(last) }
        return GestureStroke(points: points, keyCenters: Self.keyCenters,
                             keyWidth: Self.unit, keyHeight: Self.rowHeight)
    }

    private let vocabulary: [(word: String, frequency: Int)] = [
        ("байна", 8_589_973), ("байгаа", 5_247_094), ("монгол", 3_389_426),
        ("болно", 2_000_000), ("бол", 2_726_049), ("боол", 900),
        ("улсын", 3_929_696), ("сайн", 700_000), ("сайхан", 400_000),
        ("тухай", 2_088_203), ("хүн", 1_000_000), ("байх", 1_835_550),
    ]

    private var decoder: GestureDecoder { GestureDecoder(entries: vocabulary) }

    @Test func decodesAnIdealTrace() {
        for word in ["байна", "монгол", "улсын", "сайхан", "тухай"] {
            let top = decoder.decode(stroke(for: word)).first?.word
            #expect(top == word, "ideal trace for \(word) decoded as \(top ?? "nil")")
        }
    }

    @Test func decodesADeliberatelySloppyTrace() {
        // Jitter of half a key width in both axes — well past a tidy trace.
        for word in ["байна", "монгол", "улсын"] {
            let top = decoder.decode(stroke(for: word, jitter: Self.unit / 2)).first?.word
            #expect(top == word, "sloppy trace for \(word) decoded as \(top ?? "nil")")
        }
    }

    /// A doubled letter adds a zero-length segment, so бол and боол are the
    /// SAME path. Geometry cannot separate them (measured: 4.8% of the 40K
    /// vocabulary); frequency must, and the rarer twin must not win.
    @Test func repeatedLetterTwinsResolveByFrequency() {
        let bol = stroke(for: "бол")
        let bool = stroke(for: "боол")
        #expect(GestureDecoder.collapse("боол") == GestureDecoder.collapse("бол"))
        #expect(decoder.decode(bol).first?.word == "бол")
        #expect(decoder.decode(bool).first?.word == "бол",
                "the frequent twin should win an identical path")
    }

    @Test func returnsAlternativesForTheSuggestionBar() {
        let candidates = decoder.decode(stroke(for: "байна"), limit: 3)
        #expect(candidates.count > 1, "need alternatives to offer")
        #expect(candidates.map(\.score) == candidates.map(\.score).sorted(by: >),
                "candidates must arrive best-first")
    }

    @Test func ignoresStrokesThatCannotBeWords() {
        let empty = GestureStroke(points: [], keyCenters: Self.keyCenters,
                                  keyWidth: Self.unit, keyHeight: Self.rowHeight)
        #expect(decoder.decode(empty).isEmpty)
        let single = GestureStroke(points: [CGPoint(x: 10, y: 10)],
                                   keyCenters: Self.keyCenters,
                                   keyWidth: Self.unit, keyHeight: Self.rowHeight)
        #expect(decoder.decode(single).isEmpty)
    }

    // MARK: - Geometry primitives

    @Test func resamplingIsArcLengthEquidistant() {
        let line = [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)]
        let sampled = GestureDecoder.resample(line, count: 5)
        #expect(sampled.count == 5)
        #expect(sampled.map { Int($0.x.rounded()) } == [0, 25, 50, 75, 100])
    }

    @Test func shapeNormalizationDiscardsPositionAndScale() {
        let small = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 5)]
        let moved = small.map { CGPoint(x: $0.x + 500, y: $0.y + 300) }
        let scaled = small.map { CGPoint(x: $0.x * 7, y: $0.y * 7) }
        let a = GestureDecoder.normalizeShape(small)
        let b = GestureDecoder.normalizeShape(moved)
        let c = GestureDecoder.normalizeShape(scaled)
        for i in 0..<a.count {
            #expect(abs(a[i].x - b[i].x) < 1e-9, "translation must not matter")
            #expect(abs(a[i].x - c[i].x) < 1e-9, "scale must not matter")
            #expect(abs(a[i].y - c[i].y) < 1e-9)
        }
    }

    @Test func bundledVocabularyLoads() throws {
        let bundled = try #require(GestureDecoder.bundled(),
                                   "swipe-words.tsv missing from the bundle")
        #expect(bundled.vocabularyCount > 30_000)
    }

    /// Decoding runs once per stroke, not per keystroke, so the budget is
    /// ~20-30 ms. Release measures **~2.7 ms** over the full 40K vocabulary.
    /// Unoptimised builds are over a hundred times slower (~450 ms in the
    /// simulator) and say nothing about the phone, so their bound only catches
    /// a catastrophe.
    @Test func bundledDecodeIsWithinLatencyBudget() throws {
        let bundled = try #require(GestureDecoder.bundled())
        let input = stroke(for: "байна", jitter: 4)
        _ = bundled.decode(input) // warm caches
        let start = Date()
        let iterations = 20
        for _ in 0..<iterations { _ = bundled.decode(input) }
        let each = Date().timeIntervalSince(start) / Double(iterations) * 1000
        #if DEBUG
        let budget = 1000.0
        #else
        let budget = 30.0
        #endif
        #expect(each < budget, "decode averaged \(Int(each)) ms per stroke")
        print("gesture decode: \(String(format: "%.1f", each)) ms/stroke over 40K words")
    }
}

/// Deterministic jitter so a sloppy-trace failure is reproducible.
private struct SplitMix64 {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> CGFloat { CGFloat(next() >> 11) / CGFloat(1 << 53) }
}

/// Owner report 4: a precisely-traced word losing to a far more frequent one
/// that ends a key away. Run against the REAL bundled vocabulary, because the
/// failure was caused by the true frequency gap (хүн 2.09M vs хүүг 62K).
@Suite struct GestureEndpointTests {

    private static let unit: CGFloat = 32
    private static let rowHeight: CGFloat = 54
    private static let rows = [
        Array("фцужэнгшүзке"),
        Array("йыбөахролдпю"),
        Array("ячёсмитьв"),
    ]

    private static let keyCenters: [Character: CGPoint] = {
        var centers: [Character: CGPoint] = [:]
        for (r, row) in rows.enumerated() {
            let lead: CGFloat = r == 2 ? 1.5 : 0
            for (i, character) in row.enumerated() {
                centers[character] = CGPoint(
                    x: (CGFloat(i) + lead) * unit + unit / 2,
                    y: rowHeight * (CGFloat(r) + 0.5)
                )
            }
        }
        return centers
    }()

    /// A precise trace: straight legs between key centres, no jitter.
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
        return GestureStroke(points: points, keyCenters: Self.keyCenters,
                             keyWidth: Self.unit, keyHeight: Self.rowHeight)
    }

    @Test func endingPreciselyOnGBeatsAMuchMoreFrequentWordEndingOnN() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let candidates = decoder.decode(stroke("хүүг"), limit: 5)
        let words = candidates.map(\.word)
        #expect(words.first == "хүүг",
                "х→ү→г traced precisely still decoded as \(words)")
    }

    /// The converse must hold too, or the endpoint term has merely traded one
    /// systematic error for another: хүн traced to н must still win.
    @Test func endingOnNStillGivesTheFrequentWord() throws {
        let decoder = try #require(GestureDecoder.bundled())
        let words = decoder.decode(stroke("хүн"), limit: 5).map(\.word)
        #expect(words.first == "хүн", "got \(words)")
    }

    /// Case endings are the general form of the same problem — they differ only
    /// at the tail of the path.
    @Test func caseEndingsAreDistinguishedByTheirTails() throws {
        let decoder = try #require(GestureDecoder.bundled())
        for word in ["хүний", "хүнд", "улсын", "улс"] {
            let words = decoder.decode(stroke(word), limit: 5).map(\.word)
            #expect(words.first == word, "\(word) decoded as \(words)")
        }
    }

    // MARK: Words that could never be swiped (owner report, 2026-12-23)

    /// "Төгсбилэг should be swipeable but I can't no matter what." The name is
    /// in the dictionary (frequency 419) but fell below the swipe list's
    /// cutoff, and being known it was never promoted from typing either.
    @Test(arguments: ["төгсбилэг", "ганбилэг", "мөнхбилэг"])
    func rarerNamesAreInTheSwipeVocabulary(name: String) throws {
        let decoder = try #require(GestureDecoder.bundled())
        let found = decoder.decode(stroke(name), limit: 3).map(\.word)
        #expect(found.contains(name), "\(name) decoded as \(found)")
    }

    /// The hyphen has no key on the letter layer: the finger goes straight
    /// from the letter before it to the one after.
    @Test(arguments: ["бат-эрдэнэ", "хан-уул", "баян-өлгий"])
    func hyphenatedNamesAreSwipedOverTheirLetters(name: String) throws {
        let decoder = try #require(GestureDecoder.bundled())
        let found = decoder.decode(stroke(name.filter(\.isLetter)), limit: 3).map(\.word)
        #expect(found.contains(name), "\(name) decoded as \(found)")
    }

    /// ъ and щ are typed by holding ь and ш, so that is where a swipe passes.
    @Test func longPressLettersAreSwipedOverTheirBaseKey() throws {
        #expect(GestureDecoder.collapse("харъяа") == GestureDecoder.collapse("харьяа"))
        #expect(GestureDecoder.collapse("щёк") == GestureDecoder.collapse("шёк"))
        let decoder = try #require(GestureDecoder.bundled())
        let found = decoder.decode(stroke("харьяа"), limit: 3).map(\.word)
        #expect(found.contains("харъяа"), "decoded as \(found)")
    }

    /// Every word the keyboard ships for swiping can actually be swiped.
    @Test func everyBundledSwipeWordHasAPath() throws {
        let entries = try #require(GestureDecoder.bundledEntries())
        let unreachable = entries.map(\.word).filter { word in
            GestureDecoder.collapse(word).contains { Self.keyCenters[$0] == nil }
        }
        #expect(unreachable.isEmpty, "\(unreachable.prefix(10))")
    }
}
