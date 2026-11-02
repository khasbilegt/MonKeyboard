import Foundation
import Testing
@testable import MonKeyboardKit

/// main.dict carries its correction-bucket index (tools/encode_lexicon.py);
/// reading it in place must give exactly what building it in the heap gives.
@Suite struct BinaryLexiconIndexTests {
    @Test func storedIndexMatchesTheBuiltOne() throws {
        let url = try #require(SharedData.url("main", "dict"))
        let mapped = try Data(contentsOf: url, options: .alwaysMapped)
        #expect(mapped[12] != 0 || mapped[13] != 0 || mapped[14] != 0 || mapped[15] != 0,
                "main.dict has no stored index — run tools/encode_lexicon.py --reindex")
        var unindexed = Data(mapped)
        unindexed.replaceSubrange(12..<16, with: [0, 0, 0, 0])

        let stored = try BinaryLexicon(data: mapped)
        let built = try BinaryLexicon(data: unindexed)
        for typed in ["саин", "баярлала", "сайхн", "монгл", "өнөөдр", "хэрэгтй", "би", "ү"] {
            func candidates(_ lexicon: BinaryLexicon) -> [String: Int] {
                var out: [String: Int] = [:]
                lexicon.enumerateCorrectionCandidates(for: typed) { word, frequency in
                    out[word] = frequency
                    return true
                }
                return out
            }
            let a = candidates(stored), b = candidates(built)
            #expect(a == b, "\(typed): \(a.count) vs \(b.count) candidates")
            #expect(!a.isEmpty, "\(typed): no candidates")
        }
    }
}
