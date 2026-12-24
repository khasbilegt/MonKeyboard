import Foundation
import MonKeyboardKit

// Missed spaces: two words run together, typed as one.
//
//   swipe-bench split <text file>...
//
// Takes every pair of neighbouring words from the text, drops the space and
// asks the engine what a space bar press would write. Then the two ways this
// could do harm: words the dictionary lacks (hidden one by one) must not be
// split, and one-letter slips must still correct to their word. Three kinds of
// lacking word: any, those that read as two dictionary words, and names that
// do. `--dump` lists every failure.

/// A dictionary without one of its words.
private struct Lacking: Lexicon {
    let whole: any Lexicon
    let word: String
    var count: Int { whole.count - 1 }
    func contains(_ word: String) -> Bool { word.lowercased() != self.word && whole.contains(word) }
    func frequency(of word: String) -> Int? { word.lowercased() == self.word ? nil : whole.frequency(of: word) }
    func completions(of prefix: String, limit: Int) -> [String] {
        Array(whole.completions(of: prefix, limit: limit + 1).filter { $0 != word }.prefix(limit))
    }
    func hasWords(withPrefix prefix: String) -> Bool { whole.hasWords(withPrefix: prefix) }
    func enumerateCorrectionCandidates(for typed: String, _ body: (String, Int) -> Bool) {
        whole.enumerateCorrectionCandidates(for: typed) { $0 == word || body($0, $1) }
    }
    func enumerateCorrections(
        for typed: String, scorer: EditDistance.Scorer, cap: Double,
        isWorthScoring: (Int) -> Bool, _ body: (String, Double, Int) -> Void
    ) {
        whole.enumerateCorrections(for: typed, scorer: scorer, cap: cap, isWorthScoring: isWorthScoring) {
            if $0 != word { body($0, $1, $2) }
        }
    }
}

func runSplit(paths: [String], dump: Bool) {
    let lexicon = Dictionaries.bundled()
    var pairs: [(context: [String], left: String, right: String)] = []
    for path in paths {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
        for sentence in text.components(separatedBy: CharacterSet(charactersIn: ".,!?:;()\\\"\n«»—–0123456789")) {
            let words = sentence.lowercased().split(separator: " ").map(String.init)
            guard words.count >= 2, words.allSatisfy({ word in
                word.unicodeScalars.allSatisfy { (0x400...0x4FF).contains($0.value) }
            }) else { continue }
            for i in 0..<(words.count - 1) where words[i].count > 1 && words[i + 1].count > 1 {
                pairs.append((Array(words[max(0, i - 2)..<i]), words[i], words[i + 1]))
            }
        }
    }
    guard !pairs.isEmpty, let all = GestureDecoder.bundledEntries()?.map(\.word) else { return }

    var rng = Rng(state: 7)
    let missing = (0..<1_000).map { _ in all[10_000 + Int(rng.next() % UInt64(all.count - 10_000))] }
        .filter { $0.count >= 6 }
    let common = all.prefix(6_000).filter { $0.count >= 5 }
    let slips: [(typed: String, word: String)] = (0..<1_000).compactMap { _ in
        let word = common[Int(rng.next() % UInt64(common.count))]
        var letters = Array(word)
        let i = 1 + Int(rng.next() % UInt64(letters.count - 1))
        if rng.next() % 2 == 0 { letters.remove(at: i) } else { letters.swapAt(i, i - 1) }
        let typed = String(letters)
        return typed == word || lexicon.contains(typed) ? nil : (typed, word)
    }
    let engine = CorrectionEngine(lexicon: lexicon)
    func written(_ word: String, _ context: [String], by engine: CorrectionEngine) -> String {
        engine.suggestions(forCurrentWord: word, context: context).first(where: \.isAutocorrect)?.text ?? word
    }
    func percent(_ part: Int, _ whole: Int) -> String { String(format: "%.1f%%", 100 * Double(part) / Double(whole)) }

    var restored = 0, wrong = 0, joinedIsAWord = 0
    for pair in pairs {
        let typed = pair.left + pair.right, meant = pair.left + " " + pair.right
        let result = written(typed, pair.context, by: engine)
        if result == meant { restored += 1; continue }
        if result != typed { wrong += 1 }
        if lexicon.contains(typed) { joinedIsAWord += 1 }
        if dump { print("pair   \(meant) → \(result)\(lexicon.contains(typed) ? "  (a word when joined)" : "")") }
    }
    print("pairs         \(pairs.count)   restored \(percent(restored, pairs.count))"
          + "   made another word \(percent(wrong, pairs.count))   a word when joined \(percent(joinedIsAWord, pairs.count))")
    let words = dictionaryWords().sorted { $0.key < $1.key }
    func readsAsTwo(_ word: String) -> Bool {
        let c = Array(word)
        return c.count >= 6 && (3...(c.count - 3)).contains { i in
            let right = String(c[i...])
            return HarmonyChains.bundled[right] == nil && lexicon.contains(right) && lexicon.contains(String(c[..<i]))
        }
    }
    /// 500 of the words that pass, evenly from the whole list.
    func sample(_ passes: (String, Int) -> Bool) -> [String] {
        var found: [String] = [], at = 0
        while found.count < 500, at < 60_000 {
            let entry = words[Int(rng.next() % UInt64(words.count))]
            if passes(entry.key, entry.value) { found.append(entry.key) }
            at += 1
        }
        return found
    }
    // Names and places from the registries all have the count 30
    // (tools/build_dictionary.py).
    for (kind, list) in [
        ("any word   ", missing),
        ("two in one ", sample { $1 >= 60 && readsAsTwo($0) }),
        ("name       ", sample { $1 == 30 && readsAsTwo($0) }),
    ] {
        var split = 0, before = 0
        for word in list {
            let without = Lacking(whole: lexicon, word: word)
            let result = written(word, ["энэ"], by: CorrectionEngine(lexicon: without))
            let old = written(word, ["энэ"], by: CorrectionEngine(lexicon: without, restoresMissedSpaces: false))
            if old != word { before += 1 }
            if result.contains(" ") { split += 1; if dump { print("\(kind)\(word) → \(result)   (was \(old))") } }
        }
        print("lacking \(kind) \(list.count)   split \(percent(split, list.count))   changed without splits \(percent(before, list.count))")
    }
    var fixed = 0, slipSplit = 0
    for slip in slips {
        let result = written(slip.typed, ["энэ"], by: engine)
        if result == slip.word { fixed += 1 }
        if result.contains(" ") { slipSplit += 1; if dump { print("slip   \(slip.word): \(slip.typed) → \(result)") } }
    }
    print("slips         \(slips.count)   fixed \(percent(fixed, slips.count))   split \(percent(slipSplit, slips.count))")
}
