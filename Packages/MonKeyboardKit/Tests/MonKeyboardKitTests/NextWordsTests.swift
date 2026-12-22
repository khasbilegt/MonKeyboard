import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct NextWordsTests {
    @Test func searchesTheMappedFileInPlace() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("next-\(UUID().uuidString).tsv")
        // Deliberately unsorted, like the bundled file (frequency order).
        try "сайн\tбайна уу\nбай\tгэж\nа\tб в г\nсай\tхан\n".write(to: url, atomically: true, encoding: .utf8)
        let table = try #require(NextWords(url: url))
        #expect(table.successors(of: "сайн") == ["байна", "уу"])
        #expect(table.successors(of: "сай") == ["хан"])
        #expect(table.successors(of: "а") == ["б", "в", "г"])
        #expect(table.successors(of: "бай") == ["гэж"])
        #expect(table.successors(of: "са") == nil)
        #expect(table.successors(of: "сайна") == nil)
    }

    @Test func bundledTableAnswersCommonWords() throws {
        let table = try #require(NextWords.bundled)
        #expect(table.successors(of: "сайн")?.isEmpty == false)
        #expect(table.successors(of: "байна") == ["энэ", "гэж", "уу"])
    }
}
