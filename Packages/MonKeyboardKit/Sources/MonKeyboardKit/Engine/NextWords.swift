import Foundation

/// Next-word suggestions for the empty-composition state: top-3 bigram
/// successors of the 30k most frequent words, extracted from the context
/// trigram's own bigram table at build time (`next-words.tsv`, one line:
/// "word\tsucc1 succ2 succ3"). Rare context words simply miss and the bar
/// falls back to the static sentence starters.
///
/// The file stays memory-mapped and is searched in place: parsing it into
/// a `[String: [String]]` cost the keyboard 8.7 MB of resident memory. The
/// only heap kept is one sorted UInt32 line offset per entry (~120 KB).
public final class NextWords: @unchecked Sendable {

    /// The bundled table, opened on first use.
    public static let bundled: NextWords? = SharedData.url("next-words", "tsv").flatMap { NextWords(url: $0) }

    private let data: Data
    /// Start offset of each line, sorted by the line's key bytes.
    private let lines: [UInt32]

    public init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        self.data = data
        var starts: [UInt32] = []
        starts.reserveCapacity(32_768)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            var lineStart = 0
            for i in 0..<bytes.count where bytes[i] == 0x0A {
                if i > lineStart { starts.append(UInt32(lineStart)) }
                lineStart = i + 1
            }
            if lineStart < bytes.count { starts.append(UInt32(lineStart)) }
            starts.sort { Self.compareKeys(bytes, Int($0), Int($1)) < 0 }
        }
        lines = starts
    }

    /// Up to three successors of `word`, best first; nil when unknown.
    public func successors(of word: String) -> [String]? {
        let key = Array(word.utf8)
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [String]? in
            let bytes = raw.bindMemory(to: UInt8.self)
            var low = 0, high = lines.count - 1
            while low <= high {
                let mid = (low + high) / 2
                let start = Int(lines[mid])
                let order = Self.compare(bytes, start, key)
                if order == 0 {
                    // Successors run from after the tab to the end of the line.
                    let i = start + key.count + 1
                    var end = i
                    while end < bytes.count, bytes[end] != 0x0A { end += 1 }
                    guard i <= end else { return nil }
                    let text = String(decoding: UnsafeBufferPointer(rebasing: bytes[i..<end]), as: UTF8.self)
                    return text.split(separator: " ").map(String.init)
                }
                if order < 0 { low = mid + 1 } else { high = mid - 1 }
            }
            return nil
        }
    }

    /// Key of the line at `start` (up to its tab) against `key`.
    private static func compare(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ key: [UInt8]) -> Int {
        var i = start, j = 0
        while true {
            let lineEnded = i >= bytes.count || bytes[i] == 0x09 || bytes[i] == 0x0A
            let keyEnded = j >= key.count
            if lineEnded || keyEnded {
                return lineEnded && keyEnded ? 0 : (lineEnded ? -1 : 1)
            }
            if bytes[i] != key[j] { return bytes[i] < key[j] ? -1 : 1 }
            i += 1; j += 1
        }
    }

    /// Keys of the lines at `a` and `b`.
    private static func compareKeys(_ bytes: UnsafeBufferPointer<UInt8>, _ a: Int, _ b: Int) -> Int {
        var i = a, j = b
        while true {
            let aEnded = i >= bytes.count || bytes[i] == 0x09 || bytes[i] == 0x0A
            let bEnded = j >= bytes.count || bytes[j] == 0x09 || bytes[j] == 0x0A
            if aEnded || bEnded { return aEnded && bEnded ? 0 : (aEnded ? -1 : 1) }
            if bytes[i] != bytes[j] { return bytes[i] < bytes[j] ? -1 : 1 }
            i += 1; j += 1
        }
    }
}
