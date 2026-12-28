import Foundation
import MonKeyboardKit

// Prediction and correction of typed words, on real sentences.
//
//   swipe-bench predict <text file>... [--dump] [--forms]
//
// One sentence or more per line; of a tab-separated line only the last field
// is read. docs/PREDICTION.md says where the reference text comes from and
// what it measured.
//
// Types every sentence letter by letter and reports:
//   grammar only    words the dictionary lacks and the case grammar accepts,
//                   and how many of those the space bar would change. Many are
//                   misspelled. They are rare: `--forms` stops after this
//                   line, to read far more text
//   keys saved      share of key presses (letters and the space) that tapping
//                   the word as soon as it is offered makes unnecessary
//   next word       how often the word is offered before its first letter
//   correct words   finished words the space bar would have changed. Some are
//                   misspelled in the text: `--dump` lists them
//   typos           one made-up slip per word, in its real context. As in
//                   `typos`, a guard and not a tuning target
//   names           registry names, bare and with an ending: how many the
//                   space bar would change

private struct Typed {
    let word: String
    let context: [String]
}

private func words(in path: String) -> [Typed] {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
    var found: [Typed] = []
    for line in text.split(separator: "\n") {
        let last = line.split(separator: "\t").last.map(String.init) ?? ""
        for sentence in last.components(separatedBy: CharacterSet(charactersIn: ".!?…:;")) {
            var before: [String] = []
            for token in sentence.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "-" }) {
                let word = String(token)
                guard word.first != "-",
                      word.unicodeScalars.allSatisfy({ (0x400...0x4FF).contains($0.value) || $0 == "-" }) else {
                    before = []
                    continue
                }
                found.append(Typed(word: word, context: before.suffix(2)))
                before.append(word)
            }
        }
    }
    return found
}

/// `body` over 0..<count on every core, results in order.
private func concurrentMap<T: Sendable>(_ count: Int, _ body: @Sendable (Int) -> T) -> [T] {
    nonisolated(unsafe) var results = [T?](repeating: nil, count: count)
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: count) { i in
        let value = body(i)
        lock.lock(); results[i] = value; lock.unlock()
    }
    return results.compactMap { $0 }
}

func runPredict(paths: [String], dump: Bool, formsOnly: Bool) {
    let typed = paths.flatMap(words(in:))
    guard !typed.isEmpty else { return print("no text") }
    let lexicon = Dictionaries.bundled()
    let engine = CorrectionEngine(lexicon: lexicon)
    func percent(_ part: Int, _ whole: Int, digits: Int = 1) -> String {
        String(format: "%.\(digits)f%%", 100 * Double(part) / Double(max(whole, 1)))
    }
    @Sendable func written(_ word: String, _ context: [String]) -> String {
        engine.suggestions(forCurrentWord: word, context: context).first(where: \.isAutocorrect)?.text ?? word
    }
    print("words          \(typed.count)   in the dictionary \(percent(typed.filter { lexicon.contains($0.word) }.count, typed.count))")

    let isForm = concurrentMap(typed.count) { i in
        !lexicon.contains(typed[i].word) && CaseGrammar.validates(typed[i].word, lexicon: lexicon)
    }
    let forms = zip(typed, isForm).filter(\.1).map(\.0)
    let formResults = concurrentMap(forms.count) { written(forms[$0].word, forms[$0].context) }
    let changedForms = zip(forms, formResults).filter { $0.0.word != $0.1 }
    print("grammar only   \(forms.count), \(percent(forms.count, typed.count, digits: 2))   changed \(percent(changedForms.count, forms.count))")
    if formsOnly {
        if dump { for (entry, result) in changedForms { print("  \(entry.context.joined(separator: " ")) \(entry.word) → \(result)") } }
        return
    }

    // Every third word is plenty for the letter-by-letter part.
    let sample = stride(from: 0, to: typed.count, by: 3).map { typed[$0] }.filter { $0.word.count >= 2 }
    let offeredAt = concurrentMap(sample.count) { i -> Int? in
        let entry = sample[i]
        return (1..<entry.word.count).first { length in
            engine.suggestions(forCurrentWord: String(entry.word.prefix(length)), context: entry.context)
                .dropFirst().contains { $0.text == entry.word }
        }
    }
    let predicted = concurrentMap(typed.count) { i in
        engine.suggestions(forCurrentWord: "", context: typed[i].context).contains { $0.text == typed[i].word }
    }
    let keys = sample.reduce(0) { $0 + $1.word.count + 1 }
    let saved = zip(sample, offeredAt).reduce(0) { $0 + ($1.1.map { [count = $1.0.word.count] in count - $0 } ?? 0) }
    print("keys saved     \(percent(saved, keys))   offered before its last letter \(percent(offeredAt.compactMap { $0 }.count, sample.count))")

    func hits(_ passes: (Typed) -> Bool) -> String {
        let those = typed.indices.filter { passes(typed[$0]) }
        return percent(those.filter { predicted[$0] }.count, those.count)
    }
    print("next word      \(hits { _ in true })   first of a sentence \(hits { $0.context.isEmpty })"
          + "   second \(hits { $0.context.count == 1 })   later \(hits { $0.context.count == 2 })")

    let kept = concurrentMap(typed.count) { written(typed[$0].word, typed[$0].context) }
    let changed = zip(typed, kept).filter { $0.0.word != $0.1 }
    print("correct words  changed \(changed.count), \(percent(changed.count, typed.count, digits: 2))")
    if dump { for (entry, result) in changed { print("  \(entry.context.joined(separator: " ")) \(entry.word) → \(result)") } }

    // Slips, as in `typos` but in context, and also those that make another
    // word: whether such a word gives way is part of the question.
    var rng = Rng(state: 20261224)
    func roll(_ n: Int) -> Int { Int((rng.next() >> 8) % UInt64(n)) }
    let common = typed.filter { $0.word.count >= 4 && (lexicon.frequency(of: $0.word) ?? 0) >= 100 }
    let confusions: [Character: Character] = ["ө": "о", "о": "ө", "ү": "у", "у": "ү", "й": "и", "и": "й", "э": "е", "е": "э"]
    var slips: [(kind: String, typed: String, meant: Typed)] = []
    let kinds = ["omission", "neighbour", "swap", "extra", "confusion"]
    for kind in kinds where !common.isEmpty {
        var made = 0, tries = 0
        while made < 700, tries < 20_000 {
            tries += 1
            let meant = common[roll(common.count)]
            var c = Array(meant.word)
            let i = 1 + roll(c.count - 1) // the first letter is rarely wrong
            let near = KeyAdjacency.neighbors[c[i]]?.sorted() ?? []
            switch kind {
            case "omission": c.remove(at: i)
            case "swap":
                guard i + 1 < c.count else { continue }
                c.swapAt(i, i + 1)
            case "confusion":
                guard let other = confusions[c[i]] else { continue }
                c[i] = other
            default:
                guard !near.isEmpty else { continue }
                if kind == "extra" { c.insert(near[roll(near.count)], at: i) } else { c[i] = near[roll(near.count)] }
            }
            guard String(c) != meant.word else { continue }
            slips.append((kind, String(c), meant)); made += 1
        }
    }
    let queries = slips.map { (typed: $0.typed, meant: $0.meant) }
    let answers = concurrentMap(queries.count) { i -> (fixed: Bool, shown: Bool, stood: Bool) in
        let list = engine.suggestions(forCurrentWord: queries[i].typed, context: queries[i].meant.context)
        return (list.contains { $0.isAutocorrect && $0.text == queries[i].meant.word },
                list.contains { $0.text == queries[i].meant.word },
                !list.contains(where: \.isAutocorrect))
    }
    print("typos          \(slips.count)   fixed \(percent(answers.filter(\.fixed).count, slips.count))"
          + "   in the bar \(percent(answers.filter(\.shown).count, slips.count))"
          + "   left as a word \(percent(answers.filter(\.stood).count, slips.count))")
    print("  fixed by kind: " + kinds.map { kind in
        let mine = zip(slips, answers).filter { $0.0.kind == kind }
        return "\(kind) \(percent(mine.filter(\.1.fixed).count, mine.count))"
    }.joined(separator: "   "))

    // Registry names all have the count 30 (tools/build_dictionary.py).
    let names = dictionaryWords().filter { $0.value == 30 && $0.key.count >= 4 }.keys.sorted()
    guard !names.isEmpty else { return }
    let picked = (0..<600).map { _ in names[roll(names.count)] }
    let inflected = picked.flatMap { name in
        ["ын", "ийн", "тай", "тэй", "аас", "ээс"].map { name + $0 }
            .filter { !lexicon.contains($0) && CaseGrammar.validates($0, lexicon: lexicon) }
            .prefix(1)
    }
    for (kind, list) in [("bare", picked), ("inflected", inflected)] {
        for (place, context, capital) in [("first word", [], true), ("mid-sentence", ["би"], true),
                                          ("mid-sentence without its capital", ["би"], false)] {
            let list = capital ? list.map(\.capitalized) : list
            let results = concurrentMap(list.count) { written(list[$0], context) }
            let lost = zip(list, results).filter { $0.0 != $0.1 }
            print("names          \(kind), \(place): changed \(percent(lost.count, list.count)) of \(list.count)")
            if dump { print("  " + lost.prefix(40).map { "\($0.0)→\($0.1)" }.joined(separator: " ")) }
        }
    }
}
