import Foundation
import MonKeyboardKit

// Typed-word engine: keystroke latency.
//
//   swipe-bench typing
//
// Every prefix of each word below is one keystroke's query. Best of five, so
// the numbers are the engine's and not the machine's.

func runTyping() {
    let engine = CorrectionEngine(lexicon: Dictionaries.bundled())
    _ = engine.suggestions(forCurrentWord: "байгаа")
    let words = ["байна", "саин", "байгу", "монголы", "улаанбаатарт", "хэжгьэй", "өнөөдрийн", "ажиллуулахаар",
                 "сургуулийнхаа", "тйимээ", "хийгдсэнгүй"]
    var all: [(String, Double)] = []
    for word in words {
        for length in 1...word.count {
            let prefix = String(word.prefix(length))
            var best = Double.infinity
            for _ in 0..<5 {
                let start = DispatchTime.now().uptimeNanoseconds
                _ = engine.suggestions(forCurrentWord: prefix, context: ["сайн", "явж"])
                best = min(best, Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
            }
            all.append((prefix, best))
        }
    }
    let sorted = all.sorted { $0.1 > $1.1 }
    let mean = all.reduce(0) { $0 + $1.1 } / Double(all.count)
    print(String(format: "keystrokes %d   mean %.2f ms   median %.2f   p90 %.2f   max %.2f", all.count, mean,
                 sorted[all.count / 2].1, sorted[all.count / 10].1, sorted[0].1))
    print("slowest: " + sorted.prefix(12).map { String(format: "%@ %.1f", $0.0 as NSString, $0.1) }.joined(separator: "  "))
}

// Corrections on made-up typos:
//
//   swipe-bench typos [--dump]
//
// NOT a tuning target — the typos are generated, and SWIPE.md records what
// fitting to invented input did to the swipe decoder. It is a guard: a change
// meant to be faster must dump identical results, and one meant to fix a
// class of typo must not cost the others.

func runTypos(dump: Bool) {
    guard let entries = GestureDecoder.bundledEntries() else { return }
    let words = entries.prefix(6_000).map(\.word).filter { $0.count >= 4 }
    var rng = Rng(state: 20261222)
    func pick<T>(_ items: [T]) -> T { items[Int(rng.next() % UInt64(items.count))] }
    let lexicon = Dictionaries.bundled()
    let kinds = ["omission", "neighbour", "swap", "extra", "confusion", "harmony", "two errors"]
    let harmony = [("ийн", "ын"), ("ий", "ы"), ("ийг", "ыг"), ("тай", "тэй"), ("тэй", "тай"), ("аас", "ээс"), ("ээс", "аас")]
    let confusions: [Character: Character] = ["ө": "о", "о": "ө", "ү": "у", "у": "ү", "й": "и", "и": "й", "э": "е", "е": "э"]

    func mutate(_ word: String, _ kind: String) -> String? {
        var c = Array(word)
        let i = 1 + Int(rng.next() % UInt64(c.count - 1)) // the first letter is rarely wrong
        switch kind {
        case "omission": c.remove(at: i)
        case "neighbour":
            guard let near = KeyAdjacency.neighbors[c[i]]?.sorted(), !near.isEmpty else { return nil }
            c[i] = pick(near)
        case "swap":
            guard i + 1 < c.count, c[i] != c[i + 1] else { return nil }
            c.swapAt(i, i + 1)
        case "extra":
            guard let near = KeyAdjacency.neighbors[c[i]]?.sorted(), !near.isEmpty else { return nil }
            c.insert(pick(near), at: i)
        case "confusion":
            guard let at = c.indices.dropFirst().first(where: { confusions[c[$0]] != nil }) else { return nil }
            c[at] = confusions[c[at]]!
        case "harmony":
            guard let (right, wrong) = harmony.first(where: { word.hasSuffix($0.0) && word.count > $0.0.count + 2 }) else { return nil }
            return String(word.dropLast(right.count)) + wrong
        default:
            return mutate(word, "omission").flatMap { $0.count >= 4 ? mutate($0, "neighbour") : nil }
        }
        return String(c)
    }

    var cases: [(kind: String, typo: String, word: String)] = []
    for kind in kinds {
        var made = 0, tries = 0
        while made < 250, tries < 20_000 {
            tries += 1
            let word = pick(words)
            // A typo that is itself a word is not correctable by design.
            guard let typo = mutate(word, kind), typo != word, !lexicon.contains(typo) else { continue }
            cases.append((kind, typo, word)); made += 1
        }
    }
    nonisolated(unsafe) var results = [[Suggestion]](repeating: [], count: cases.count)
    let engine = CorrectionEngine(lexicon: lexicon)
    let lock = NSLock()
    let queries = cases.map(\.typo)
    DispatchQueue.concurrentPerform(iterations: cases.count) { i in
        let list = engine.suggestions(forCurrentWord: queries[i], context: i % 2 == 0 ? [] : ["энэ"])
        lock.lock(); results[i] = list; lock.unlock()
    }
    if dump {
        for (c, list) in zip(cases, results) {
            print("\(c.kind)\t\(c.typo)\t\(c.word)\t" + list.map { $0.text + ($0.isAutocorrect ? "*" : "") + ($0.isQuoted ? "?" : "") }.joined(separator: " "))
        }
        return
    }
    for kind in kinds {
        let mine = zip(cases, results).filter { $0.0.kind == kind }
        let applied = mine.filter { c, list in list.contains { $0.isAutocorrect && $0.text == c.word } }.count
        let shown = mine.filter { c, list in list.contains { $0.text == c.word } }.count
        print("\(kind.padding(toLength: 12, withPad: " ", startingAt: 0)) corrected \(applied)/\(mine.count)   in the bar \(shown)/\(mine.count)")
    }
}
