import Foundation
import SQLite3
import Testing
@testable import MonKeyboardKit

@Suite struct UserStoreTests {

    private func makeStore() throws -> UserStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkb-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try #require(UserStore(directory: dir))
    }

    @Test func addedAndRemovedWordsAreSharedSeparately() throws {
        let store = try makeStore()
        store.addWord("Төгсбилэг")
        store.excludeWord("болхоор")
        for (list, row) in [(SharedList.added, ["added", "төгсбилэг"]), (.removed, ["removed", "болхоор"])] {
            let rows = store.tsv(of: list).split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }
            try #require(rows.count == 2)
            #expect(rows[0] == ["list", "word", "date"])
            #expect(Array(rows[1].prefix(2)) == row)
            #expect(rows[1][2].wholeMatch(of: /20\d\d-\d\d-\d\d/) != nil)
            let file = try store.writeFile(of: list)
            defer { try? FileManager.default.removeItem(at: file) }
            #expect(file.lastPathComponent.hasPrefix("MonKeyboard-\(row[0])-words-"))
            #expect(try String(contentsOf: file, encoding: .utf8) == store.tsv(of: list))
        }
    }

    @Test func shortcutExportHoldsEveryShortcutOnItsOwnLine() throws {
        let store = try makeStore()
        #expect(store.tsv(of: .shortcuts) == "shortcut\ttext\n")
        store.setShortcut(trigger: "бб", expansion: "Баярлалаа")
        store.setShortcut(trigger: "хаяг", expansion: "Улаанбаатар\n1-р\tхороо \\ 2")
        #expect(store.tsv(of: .shortcuts) == """
            shortcut\ttext
            бб\tБаярлалаа
            хаяг\tУлаанбаатар\\n1-р\\tхороо \\\\ 2

            """)
        let file = try store.writeFile(of: .shortcuts)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(file.lastPathComponent.hasPrefix("MonKeyboard-shortcuts-"))
        #expect(try String(contentsOf: file, encoding: .utf8) == store.tsv(of: .shortcuts))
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

    /// A word tapped in from the bar and then removed with a long press
    /// leaves Миний үгс; teaching it again takes it off the removed list.
    @Test func aWordIsNeverInBothLists() throws {
        let store = try makeStore()
        store.addWord("Хасбилэгт")
        store.excludeWord("хасбилэгт")
        #expect(store.words().isEmpty)
        #expect(store.excludedWords() == ["хасбилэгт"])

        store.addWord("хасбилэгт")
        #expect(store.words() == ["хасбилэгт"])
        #expect(store.excludedWords().isEmpty)
    }

    /// Stores written before the rule may hold a word in both lists: the
    /// later action wins when the store opens.
    @Test func openingResolvesWordsAlreadyInBothLists() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mkb-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("monkeyboard.db").path
        var db: OpaquePointer?
        #expect(sqlite3_open(url, &db) == SQLITE_OK)
        sqlite3_exec(db, """
        CREATE TABLE user_words (word TEXT PRIMARY KEY, created_at REAL NOT NULL);
        CREATE TABLE excluded_words (word TEXT PRIMARY KEY, created_at REAL NOT NULL);
        INSERT INTO user_words VALUES ('removedlater', 1), ('addedlater', 5), ('onlymine', 1);
        INSERT INTO excluded_words VALUES ('removedlater', 2), ('addedlater', 4), ('onlyremoved', 1);
        """, nil, nil, nil)
        sqlite3_close(db)

        let store = try #require(UserStore(directory: dir))
        #expect(Set(store.words()) == ["addedlater", "onlymine"])
        #expect(store.excludedWords() == ["removedlater", "onlyremoved"])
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
