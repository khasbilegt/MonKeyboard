import Foundation
import MonKeyboardKit

// Run-together words in the dictionary: two words whose space went missing in
// the corpus (сайнбайна), told from real words by how much more often the pair
// is written apart.
//
//   swipe-bench runons [least ratio, default 50]
//
// Prints: joined, its count, the pair, the pair's expected count, the ratio,
// and why it may be one word after all: "ending" (the right half is a bare
// ending), "form" (the case grammar reads it as a form of a word).

/// Every word of main.dict with its count.
func dictionaryWords() -> [String: Int] {
    guard let url = SharedData.url("main", "dict"), let data = try? Data(contentsOf: url) else { return [:] }
    func u32(_ at: Int) -> Int { Int(data[at]) | Int(data[at+1]) << 8 | Int(data[at+2]) << 16 | Int(data[at+3]) << 24 }
    let count = u32(4), freqs = 16 + 4 * (count + 1), blob = freqs + 4 * count
    var words: [String: Int] = [:]
    words.reserveCapacity(count)
    for i in 0..<count {
        let word = String(decoding: data[(blob + u32(16 + 4 * i))..<(blob + u32(16 + 4 * (i + 1)))], as: UTF8.self)
        words[word] = u32(freqs + 4 * i)
    }
    return words
}

func runRunOns(minimumRatio: Double) {
    guard let model = ContextModel.bundled else { return }
    let lexicon = Dictionaries.bundled()
    let lnTokens = log(806_832_999.0)
    let words = dictionaryWords()
    var found: [(String, Int, String, Double, Double)] = []
    for (word, frequency) in words where word.count >= 5 && !word.contains("-") {
        let c = Array(word)
        var best: (String, Double)?
        for i in 2...(c.count - 2) {
            let left = String(c[..<i]), right = String(c[i...])
            guard words[left] != nil, words[right] != nil,
                  let l = model.score(word: left, context: []),
                  let r = model.score(word: right, context: [left]) else { continue }
            let expected = exp((l + r) * log(10.0) + lnTokens)
            if expected > best?.1 ?? 0 { best = (left + " " + right, expected) }
        }
        if let best, best.1 / Double(frequency) >= minimumRatio {
            found.append((word, frequency, best.0, best.1, best.1 / Double(frequency)))
        }
    }
    for f in found.sorted(by: { ($0.1, $0.0) > ($1.1, $1.0) }) {
        let right = f.2.split(separator: " ").last.map(String.init) ?? ""
        let doubt = HarmonyChains.bundled[right] != nil ? "ending"
            : CaseGrammar.validates(f.0, lexicon: lexicon) ? "form" : ""
        print("\(f.0)\t\(f.1)\t\(f.2)\t\(Int(f.3))\t\(Int(f.4))\t\(doubt)")
    }
}
