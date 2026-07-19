import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct BinaryLexiconTests {

    /// Encode the seed list and verify the binary behaves identically to the
    /// in-memory lexicon.
    @Test func roundtripMatchesMemoryLexicon() throws {
        let seedURL = Bundle.module.url(forResource: "seed-words", withExtension: "tsv")
        let tsv = try String(contentsOf: try #require(seedURL), encoding: .utf8)
        let memory = MemoryLexicon(tsv: tsv)

        let entries: [(String, Int)] = tsv.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t")
            guard parts.count == 2, let freq = Int(parts[1]) else { return nil }
            let word = String(parts[0])
            guard !word.contains(" ") else { return nil }
            return (word, freq)
        }
        let binary = try BinaryLexicon(data: BinaryLexicon.encode(entries: entries))

        #expect(binary.count == memory.count)
        for word in ["сайн", "байна", "өнөөдөр", "баярлалаа", "төгрөг"] {
            #expect(binary.contains(word), Comment(rawValue: word))
            #expect(binary.frequency(of: word) == memory.frequency(of: word))
        }
        #expect(!binary.contains("саин"))
        #expect(binary.completions(of: "сай", limit: 5) == memory.completions(of: "сай", limit: 5))
        #expect(binary.contains("Сайн")) // case-insensitive

        var memoryPool = Set<String>(), binaryPool = Set<String>()
        memory.enumerateCorrectionCandidates(for: "саин") { word, _ in
            memoryPool.insert(word); return true
        }
        binary.enumerateCorrectionCandidates(for: "саин") { word, _ in
            binaryPool.insert(word); return true
        }
        #expect(memoryPool == binaryPool)
    }

    @Test func engineBehavesIdenticallyOnBinary() throws {
        let seedURL = try #require(Bundle.module.url(forResource: "seed-words", withExtension: "tsv"))
        let tsv = try String(contentsOf: seedURL, encoding: .utf8)
        let entries: [(String, Int)] = tsv.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t")
            guard parts.count == 2, let freq = Int(parts[1]), !parts[0].contains(" ") else { return nil }
            return (String(parts[0]), freq)
        }
        let engine = CorrectionEngine(lexicon: try BinaryLexicon(data: BinaryLexicon.encode(entries: entries)))

        let auto = engine.suggestions(forCurrentWord: "саин").first { $0.isAutocorrect }
        #expect(auto?.text == "сайн")
    }

    @Test func rejectsGarbageData() {
        #expect(throws: BinaryLexicon.FormatError.self) {
            _ = try BinaryLexicon(data: Data([1, 2, 3]))
        }
        #expect(throws: BinaryLexicon.FormatError.self) {
            _ = try BinaryLexicon(data: Data("XXXXGARBAGEGARBAGE".utf8))
        }
    }
}
