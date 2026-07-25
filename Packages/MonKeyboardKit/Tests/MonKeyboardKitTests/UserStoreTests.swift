import Foundation
import Testing
@testable import MonKeyboardKit

@Suite struct UserStoreTests {

    private func makeStore() throws -> UserStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkb-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try #require(UserStore(directory: dir))
    }

    @Test func excludedWordCRUD() throws {
        let store = try makeStore()
        #expect(store.excludedWords().isEmpty)

        store.excludeWord("Бөйна") // stored lowercased
        store.excludeWord("болхоор")
        store.excludeWord("  ") // rejected
        store.excludeWord("хоёр үг") // rejected: contains space

        #expect(store.excludedWords() == ["бөйна", "болхоор"])
        #expect(store.isExcluded("бөйна"))
        #expect(store.isExcluded("БӨЙНА"), "case-insensitive lookup")
        #expect(!store.isExcluded("байна"))

        store.unexcludeWord("бөйна")
        #expect(store.excludedWords() == ["болхоор"])
    }

    /// Exclusions and personal words are independent lists — banishing a
    /// dictionary typo must not disturb what the user has taught.
    @Test func exclusionsAndUserWordsAreSeparate() throws {
        let store = try makeStore()
        store.addWord("оюутэлмэн")
        store.excludeWord("бөйна")
        #expect(store.words() == ["оюутэлмэн"])
        #expect(store.excludedWords() == ["бөйна"])
        #expect(!store.isExcluded("оюутэлмэн"))
        #expect(!store.containsWord("бөйна"))
    }

    @Test func wordCRUD() throws {
        let store = try makeStore()
        #expect(store.words().isEmpty)

        store.addWord("Хасбилэгт")
        store.addWord("оюутэлмэн")
        store.addWord("  ") // rejected
        store.addWord("хоёр үг") // rejected: contains space

        #expect(store.words().count == 2)
        #expect(store.containsWord("хасбилэгт")) // lowercased on write
        #expect(store.containsWord("ХАСБИЛЭГТ")) // and on read

        store.removeWord("хасбилэгт")
        #expect(!store.containsWord("хасбилэгт"))
        #expect(store.words() == ["оюутэлмэн"])
    }

    @Test func shortcutCRUD() throws {
        let store = try makeStore()
        store.setShortcut(trigger: "бб", expansion: "Баярлалаа")
        store.setShortcut(trigger: "СУ", expansion: "Сайн уу")
        store.setShortcut(trigger: "", expansion: "х") // rejected

        let map = store.shortcutMap()
        #expect(map == ["бб": "Баярлалаа", "су": "Сайн уу"])

        store.setShortcut(trigger: "бб", expansion: "Баярлалаа шүү") // upsert
        #expect(store.shortcutMap()["бб"] == "Баярлалаа шүү")

        store.removeShortcut(trigger: "бб")
        #expect(store.shortcutMap()["бб"] == nil)
    }

    @Test func persistsAcrossReopen() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkb-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        try #require(UserStore(directory: dir)).addWord("тэсо")
        let reopened = try #require(UserStore(directory: dir))
        #expect(reopened.containsWord("тэсо"))
    }
}
