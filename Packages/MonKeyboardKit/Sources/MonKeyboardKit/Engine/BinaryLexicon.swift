import Foundation

/// Corpus-scale lexicon backed by the compiled `main.dict` binary, memory-
/// mapped so the OS pages it in on demand (keyboard extensions live under a
/// ~60 MB jetsam ceiling — resident memory must stay small).
///
/// Format (little-endian), produced by `tools/encode_lexicon.py`:
///   0        "MKD1" magic
///   4        u32 count
///   8        u32 blob length in bytes
///   12       u32 offset of the bucket index section, 0 if absent
///   16       (count+1) × u32  word offsets into blob (sorted by UTF-8 bytes)
///   …        count × u32      frequencies
///   …        blob             concatenated UTF-8 words
///   (4-aligned) bucket index: u32 B; B × u32 keys ascending; (B+1) × u32
///            bucket starts; count × u32 ids, each bucket by frequency
///            descending. Read in place; files without it get the index
///            built in the heap (it cost the keyboard ~7 MB for main.dict).
public final class BinaryLexicon: Lexicon, @unchecked Sendable {

    // Immutable after init; @unchecked because Data isn't formally Sendable
    // across all platforms but is never mutated here.
    private let data: Data
    private let wordCount: Int
    private let offsetsBase: Int
    private let frequenciesBase: Int
    private let blobBase: Int
    /// (first letter, length) → word ids. Keys pack the first character's
    /// UTF-8 bytes and the character count. Read from the file's index
    /// section when it has one; otherwise built once at load from raw bytes.
    private enum Buckets {
        case mapped(count: Int, keys: Int, starts: Int, ids: Int)
        case built([UInt32: [UInt32]])
    }
    private let buckets: Buckets

    private static func bucketKey(_ b0: UInt8, _ b1: UInt8, _ length: Int) -> UInt32 {
        UInt32(b0) << 16 | UInt32(b1) << 8 | UInt32(min(length, 255))
    }

    public enum FormatError: Error {
        case badMagic, truncated
    }

    public convenience init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .alwaysMapped))
    }

    public init(data: Data) throws {
        guard data.count >= 16 else { throw FormatError.truncated }
        guard data[0] == 0x4D, data[1] == 0x4B, data[2] == 0x44, data[3] == 0x31 else {
            throw FormatError.badMagic
        }
        func u32(_ offset: Int) -> UInt32 {
            UInt32(data[offset])
                | UInt32(data[offset + 1]) << 8
                | UInt32(data[offset + 2]) << 16
                | UInt32(data[offset + 3]) << 24
        }
        let count = Int(u32(4))
        let blobLength = Int(u32(8))
        let indexOffset = Int(u32(12))
        let offsets = 16
        let frequencies = offsets + (count + 1) * 4
        let blob = frequencies + count * 4
        guard data.count >= blob + blobLength else { throw FormatError.truncated }

        self.data = data
        wordCount = count
        offsetsBase = offsets
        frequenciesBase = frequencies
        blobBase = blob

        if indexOffset != 0 {
            guard data.count >= indexOffset + 4 else { throw FormatError.truncated }
            let bucketCount = Int(u32(indexOffset))
            let keys = indexOffset + 4
            let starts = keys + bucketCount * 4
            let ids = starts + (bucketCount + 1) * 4
            guard data.count >= ids + count * 4 else { throw FormatError.truncated }
            buckets = .mapped(count: bucketCount, keys: keys, starts: starts, ids: ids)
            return
        }

        var index: [UInt32: [UInt32]] = [:]
        index.reserveCapacity(2048)
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            func u32At(_ offset: Int) -> UInt32 {
                UInt32(bytes[offset])
                    | UInt32(bytes[offset + 1]) << 8
                    | UInt32(bytes[offset + 2]) << 16
                    | UInt32(bytes[offset + 3]) << 24
            }
            for id in 0..<count {
                let start = blob + Int(u32At(offsets + id * 4))
                let end = blob + Int(u32At(offsets + (id + 1) * 4))
                guard end > start else { continue }
                var characters = 0
                for i in start..<end where bytes[i] & 0xC0 != 0x80 {
                    characters += 1
                }
                let b1: UInt8 = start + 1 < end ? bytes[start + 1] : 0
                index[Self.bucketKey(bytes[start], b1, characters), default: []]
                    .append(UInt32(id))
            }
            // Descending frequency within each bucket enables engine-side
            // pruning. Sorted here so comparisons read raw bytes directly.
            for key in index.keys {
                index[key]?.sort {
                    u32At(frequencies + Int($0) * 4) > u32At(frequencies + Int($1) * 4)
                }
            }
        }
        buckets = .built(index)
    }

    // MARK: - Raw access

    private func u32(_ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }

    private func wordBytes(_ id: Int) -> Data {
        let start = blobBase + Int(u32(offsetsBase + id * 4))
        let end = blobBase + Int(u32(offsetsBase + (id + 1) * 4))
        return data[start..<end]
    }

    private func word(_ id: Int) -> String {
        String(bytes: wordBytes(id), encoding: .utf8) ?? ""
    }

    private func frequency(id: Int) -> Int {
        Int(u32(frequenciesBase + id * 4))
    }

    /// First id whose word is >= the given UTF-8 key (binary search).
    private func lowerBound(_ key: [UInt8]) -> Int {
        var low = 0, high = wordCount
        while low < high {
            let mid = (low + high) / 2
            if wordBytes(mid).lexicographicallyPrecedes(key) {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    private func find(_ word: String) -> Int? {
        let key = Array(word.utf8)
        let id = lowerBound(key)
        guard id < wordCount, Array(wordBytes(id)) == key else { return nil }
        return id
    }

    // MARK: - Lexicon

    public var count: Int { wordCount }

    public func contains(_ word: String) -> Bool {
        find(word.lowercased()) != nil
    }

    public func frequency(of word: String) -> Int? {
        find(word.lowercased()).map(frequency(id:))
    }

    public func hasWords(withPrefix prefix: String) -> Bool {
        let key = Array(prefix.lowercased().utf8)
        let id = lowerBound(key)
        guard id < wordCount else { return false }
        let bytes = wordBytes(id)
        return bytes.count >= key.count && bytes.prefix(key.count).elementsEqual(key)
    }

    public func completions(of prefix: String, limit: Int) -> [String] {
        guard !prefix.isEmpty else { return [] }
        let p = prefix.lowercased()
        let key = Array(p.utf8)

        var results: [(String, Int)] = []
        var id = lowerBound(key)
        while id < wordCount {
            let bytes = wordBytes(id)
            guard bytes.count >= key.count, bytes.prefix(key.count).elementsEqual(key) else { break }
            if bytes.count > key.count {
                results.append((word(id), frequency(id: id)))
            }
            id += 1
        }
        return results
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map(\.0)
    }

    public func enumerateCorrectionCandidates(
        for typed: String,
        _ body: (_ word: String, _ frequency: Int) -> Bool
    ) {
        let length = typed.count
        for first in plausibleFirstLetters(for: typed) {
            let utf8 = Array(String(first).utf8)
            let b0 = utf8[0]
            let b1: UInt8 = utf8.count > 1 ? utf8[1] : 0
            for candidateLength in max(1, length - 2)...(length + 2) {
                for id in bucket(Self.bucketKey(b0, b1, candidateLength)) {
                    if !body(word(id), frequency(id: id)) {
                        break // rest of this bucket is lower-frequency
                    }
                }
            }
        }
    }

    /// Word ids in one correction bucket, most frequent first.
    private func bucket(_ key: UInt32) -> [Int] {
        switch buckets {
        case .built(let index):
            return index[key]?.map(Int.init) ?? []
        case let .mapped(count, keys, starts, ids):
            var low = 0, high = count - 1
            while low <= high {
                let mid = (low + high) / 2
                let candidate = u32(keys + mid * 4)
                if candidate == key {
                    let from = Int(u32(starts + mid * 4))
                    let to = Int(u32(starts + (mid + 1) * 4))
                    return (from..<to).map { Int(u32(ids + $0 * 4)) }
                }
                if candidate < key { low = mid + 1 } else { high = mid - 1 }
            }
            return []
        }
    }

    // MARK: - Encoding (tests and tooling verification)

    /// Build the binary image from entries — the Swift mirror of what
    /// `tools/build_dictionary.py` emits.
    public static func encode(entries: [(word: String, frequency: Int)]) -> Data {
        let sorted = entries
            .map { (Array($0.word.lowercased().utf8), $0.frequency) }
            .sorted { $0.0.lexicographicallyPrecedes($1.0) }

        var blob: [UInt8] = []
        var offsets: [UInt32] = [0]
        var frequencies: [UInt32] = []
        for (bytes, freq) in sorted {
            blob.append(contentsOf: bytes)
            offsets.append(UInt32(blob.count))
            frequencies.append(UInt32(freq))
        }

        var out = Data()
        out.append(contentsOf: [0x4D, 0x4B, 0x44, 0x31]) // MKD1
        func appendU32(_ value: UInt32) {
            out.append(contentsOf: [
                UInt8(value & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 24) & 0xFF),
            ])
        }
        appendU32(UInt32(sorted.count))
        appendU32(UInt32(blob.count))
        appendU32(0)
        offsets.forEach(appendU32)
        frequencies.forEach(appendU32)
        out.append(contentsOf: blob)
        return out
    }
}

/// Picks the best available bundled dictionary: the compiled corpus binary
/// when present, the seed list otherwise.
public enum Dictionaries {
    public static func bundled() -> any Lexicon {
        if let url = SharedData.url("main", "dict"),
           let lexicon = try? BinaryLexicon(url: url) {
            return lexicon
        }
        return MemoryLexicon.bundledSeed()
    }
}
