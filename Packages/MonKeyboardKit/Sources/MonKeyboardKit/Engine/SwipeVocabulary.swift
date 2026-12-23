import Foundation

/// The words a swipe can resolve to, packed so that a hundred thousand of them
/// cost the keyboard little memory and no time on the main thread.
///
/// The words themselves stay in the memory-mapped list file (or in one byte
/// buffer, for lists built in memory); a `String` is only made for the handful
/// of candidates a stroke ends up with. Everything is read from the UTF-8 bytes
/// directly: going through `Character` made parsing the list the slowest thing
/// the keyboard did, and it did it under the user's first swipe.
struct SwipeVocabulary: Sendable {

    // MARK: Keys

    /// Letters with a key of their own. A word's path is a row of ids into
    /// this; ids are fixed, so every vocabulary shares them.
    static let keyLetters: [Character] = MongolianLayout.letterRows.flatMap { $0 }.map(Character.init)

    /// Marks a code point with no key: skipped (hyphen) or disqualifying.
    private static let noKey: UInt8 = 0xFF

    /// Key id by code point offset from U+0400, long-press letters under the
    /// key they hide beneath (щ on ш, ъ on ь).
    private static let keyByOffset: [UInt8] = {
        var table = [UInt8](repeating: noKey, count: 0x100)
        func assign(_ letter: Character, _ id: Int) {
            guard let scalar = letter.unicodeScalars.first?.value, (0x400..<0x500).contains(scalar) else { return }
            table[Int(scalar) - 0x400] = UInt8(id)
        }
        for (id, letter) in keyLetters.enumerated() { assign(letter, id) }
        for (base, alternates) in MongolianLayout.alternates {
            guard let id = keyLetters.firstIndex(of: Character(base)) else { continue }
            for alternate in alternates where alternate.count == 1 && alternate != base {
                assign(Character(alternate), id)
            }
        }
        return table
    }()

    struct Pair: Hashable, Sendable { let first: UInt8; let last: UInt8 }

    // MARK: Storage

    private let text: Data
    private var wordStarts: [UInt32] = []
    private var wordLengths: [UInt8] = []
    /// ln(corpus frequency).
    private(set) var logFrequency: [Float] = []
    /// Word i's key ids are `keys[keyStarts[i]..<keyStarts[i+1]]`.
    private var keys: [UInt8] = []
    private var keyStarts: [UInt32] = [0]
    /// (first key, last key) → word indices.
    private(set) var buckets: [Pair: [UInt32]] = [:]

    var count: Int { wordLengths.count }

    func word(_ index: Int) -> String {
        let start = text.startIndex + Int(wordStarts[index])
        return String(decoding: text[start..<(start + Int(wordLengths[index]))], as: UTF8.self)
    }

    func keySequence(_ index: Int) -> ArraySlice<UInt8> {
        keys[Int(keyStarts[index])..<Int(keyStarts[index + 1])]
    }

    /// Index of each of `words` that is in here, found in one pass.
    func indices(of words: some Sequence<String>) -> [String: Int] {
        var wanted: [UInt64: [String]] = [:]
        for word in words {
            wanted[Self.hash(word.utf8), default: []].append(word)
        }
        guard !wanted.isEmpty else { return [:] }
        var found: [String: Int] = [:]
        text.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            for index in 0..<count {
                let start = Int(wordStarts[index])
                let slice = UnsafeBufferPointer(rebasing: bytes[start..<(start + Int(wordLengths[index]))])
                guard let words = wanted[Self.hash(slice)] else { continue }
                for word in words where word.utf8.elementsEqual(slice) { found[word] = index }
            }
        }
        return found
    }

    private static func hash(_ bytes: some Sequence<UInt8>) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325 // FNV-1a
        for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
        return hash
    }

    // MARK: Building

    /// From `word<TAB>count` lines, most frequent first.
    init(tabSeparated text: Data) {
        self.text = text
        text.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let expected = bytes.count / 20
            wordStarts.reserveCapacity(expected)
            wordLengths.reserveCapacity(expected)
            logFrequency.reserveCapacity(expected)
            keyStarts.reserveCapacity(expected)
            keys.reserveCapacity(expected * 8)
            var lineStart = 0
            while lineStart < bytes.count {
                var tab = -1, end = lineStart
                while end < bytes.count, bytes[end] != 0x0A {
                    if bytes[end] == 0x09, tab < 0 { tab = end }
                    end += 1
                }
                if tab > lineStart, tab + 1 < end {
                    var frequency = 0, valid = true
                    for i in (tab + 1)..<end {
                        let digit = Int(bytes[i]) - 0x30
                        guard digit >= 0, digit <= 9 else { valid = false; break }
                        frequency = frequency * 10 + digit
                    }
                    if valid { append(bytes, lineStart..<tab, frequency: frequency) }
                }
                lineStart = end + 1
            }
        }
    }

    init(entries: [(word: String, frequency: Int)]) {
        var text = Data()
        for (word, frequency) in entries {
            text.append(contentsOf: word.utf8)
            text.append(0x09)
            text.append(contentsOf: String(max(frequency, 1)).utf8)
            text.append(0x0A)
        }
        self.init(tabSeparated: text)
    }

    /// Words with no path (one key, or a letter this layout lacks) are left out.
    private mutating func append(_ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>, frequency: Int) {
        guard range.count <= Int(UInt8.max) else { return }
        let firstKey = keys.count
        var i = range.lowerBound
        while i < range.upperBound {
            let lead = bytes[i]
            if lead < 0x80 {
                // A hyphen has no key: the finger goes straight past it.
                // Latin letters and digits cannot be swiped on this layer.
                let isLetterOrDigit = (0x30...0x39).contains(lead) || (0x41...0x5A).contains(lead)
                    || (0x61...0x7A).contains(lead)
                guard !isLetterOrDigit else { keys.removeSubrange(firstKey...); return }
                i += 1
                continue
            }
            guard lead & 0xE0 == 0xC0, i + 1 < range.upperBound else { keys.removeSubrange(firstKey...); return }
            let scalar = (Int(lead & 0x1F) << 6) | Int(bytes[i + 1] & 0x3F)
            let key = (0x400..<0x500).contains(scalar) ? Self.keyByOffset[scalar - 0x400] : Self.noKey
            guard key != Self.noKey else { keys.removeSubrange(firstKey...); return }
            if keys.count == firstKey || keys[keys.count - 1] != key { keys.append(key) }
            i += 2
        }
        guard keys.count - firstKey >= 2 else { keys.removeSubrange(firstKey...); return }
        buckets[Pair(first: keys[firstKey], last: keys[keys.count - 1]), default: []].append(UInt32(count))
        wordStarts.append(UInt32(range.lowerBound))
        wordLengths.append(UInt8(range.count))
        logFrequency.append(Float(log(Double(max(frequency, 1)))))
        keyStarts.append(UInt32(keys.count))
    }

    // MARK: The shipped list

    /// `swipe-words.tsv`, read once per process. Nil if the file is missing.
    /// Safe from any thread: the first caller reads it, the others wait.
    static let bundled: SwipeVocabulary? = {
        guard let url = SharedData.url("swipe-words", "tsv"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        let vocabulary = SwipeVocabulary(tabSeparated: data)
        return vocabulary.count > 0 ? vocabulary : nil
    }()
}
