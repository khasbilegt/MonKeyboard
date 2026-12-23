import Foundation
import SQLite3

/// User data shared between app and keyboard: personal words and text
/// shortcuts. Plain SQLite (no Core Data — the keyboard's launch path must
/// stay lean). Not thread-safe by design: the app uses it from the main
/// actor; the keyboard takes immutable snapshots at appearance time.
public final class UserStore {

    private var db: OpaquePointer?
    static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Store in the App Group container — reachable by the app always, and
    /// by the keyboard only with Full Access. Returns nil when unreachable.
    ///
    /// Unsigned development builds carry no App Group entitlement, so the
    /// container is nil; fall back to Application Support there (app-local,
    /// which is fine — dev testing runs through the in-app Keyboard Lab).
    public static func shared() -> UserStore? {
        if let container = AppGroup.containerURL {
            return UserStore(directory: container)
        }
        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        ).first else { return nil }
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return UserStore(directory: support)
    }

    public init?(directory: URL) {
        let url = directory.appendingPathComponent("monkeyboard.db")
        guard sqlite3_open(url.path, &db) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        exec("""
        CREATE TABLE IF NOT EXISTS user_words (
            word TEXT PRIMARY KEY,
            created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS shortcuts (
            trigger TEXT PRIMARY KEY,
            expansion TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS excluded_words (
            word TEXT PRIMARY KEY,
            created_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS learned_words (
            word TEXT PRIMARY KEY,
            count INTEGER NOT NULL,
            last_used REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS learned_bigrams (
            previous TEXT NOT NULL,
            word TEXT NOT NULL,
            count INTEGER NOT NULL,
            last_used REAL NOT NULL,
            PRIMARY KEY (previous, word)
        );
        CREATE TABLE IF NOT EXISTS swipe_lessons (
            id TEXT PRIMARY KEY,
            word TEXT NOT NULL,
            path BLOB NOT NULL,
            count INTEGER NOT NULL,
            last_used REAL NOT NULL
        );
        """)
        resolveWordsInBothLists()
    }

    /// A word is either the user's or removed, never both. Stores written
    /// before that rule could hold a word in both lists (a tapped-in word
    /// later removed with a long press stayed in Миний үгс); the later of
    /// the two actions wins.
    private func resolveWordsInBothLists() {
        exec("BEGIN; \(Self.wordsInBothListsSQL) COMMIT;")
    }

    static let wordsInBothListsSQL = """
        DELETE FROM user_words WHERE word IN (
            SELECT u.word FROM user_words u JOIN excluded_words e ON e.word = u.word
            WHERE e.created_at >= u.created_at
        );
        DELETE FROM excluded_words WHERE word IN (
            SELECT e.word FROM excluded_words e JOIN user_words u ON u.word = e.word
            WHERE u.created_at > e.created_at
        );
        """

    deinit {
        sqlite3_close(db)
    }

    /// Run `body` as one transaction: all of it, or (if anything in it fails)
    /// none. Waits a few seconds for a keyboard that is writing.
    func transaction(_ body: () -> Bool) -> Bool {
        sqlite3_busy_timeout(db, 5000)
        defer { sqlite3_busy_timeout(db, 0) }
        guard exec("BEGIN IMMEDIATE") else { return false }
        if body(), exec("COMMIT") { return true }
        exec("ROLLBACK")
        return false
    }

    @discardableResult
    func exec(_ sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    // MARK: - Words

    public func words() -> [String] {
        query("SELECT word FROM user_words ORDER BY created_at DESC") { statement in
            String(cString: sqlite3_column_text(statement, 0))
        }
    }

    /// A word table's rows with the day each was entered, newest first.
    func datedWords(in table: String) -> [(word: String, date: Date)] {
        query("SELECT word, created_at FROM \(table) ORDER BY created_at DESC, word") { statement in
            (String(cString: sqlite3_column_text(statement, 0)),
             Date(timeIntervalSince1970: sqlite3_column_double(statement, 1)))
        }
    }

    /// Teaching a word also takes it off the removed list: the user wants
    /// it after all.
    public func addWord(_ word: String) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return }
        exec("BEGIN")
        run("INSERT OR REPLACE INTO user_words (word, created_at) VALUES (?, ?)") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
            sqlite3_bind_double(statement, 2, Date().timeIntervalSince1970)
        }
        run("DELETE FROM excluded_words WHERE word = ?") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
        }
        exec("COMMIT")
    }

    public func removeWord(_ word: String) {
        run("DELETE FROM user_words WHERE word = ?") { statement in
            sqlite3_bind_text(statement, 1, word.lowercased(), -1, Self.transient)
        }
    }

    public func containsWord(_ word: String) -> Bool {
        !query("SELECT 1 FROM user_words WHERE word = ?", bind: { statement in
            sqlite3_bind_text(statement, 1, word.lowercased(), -1, Self.transient)
        }, row: { _ in true }).isEmpty
    }

    // MARK: - Excluded words

    /// Words the user has banished from suggestions (dictionary typos they got
    /// tired of seeing). Excluding a word also makes it *unknown*, so typing
    /// it autocorrects to a real word instead of standing as-is.
    public func excludedWords() -> Set<String> {
        Set(query("SELECT word FROM excluded_words") { statement in
            String(cString: sqlite3_column_text(statement, 0))
        })
    }

    /// Removing a word the user taught (tapped in, or added in the app) also
    /// drops it from their words — otherwise it stays listed in Миний үгс
    /// and keeps feeding suggestions and swipe.
    public func excludeWord(_ word: String) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return }
        exec("BEGIN")
        run("INSERT OR REPLACE INTO excluded_words (word, created_at) VALUES (?, ?)") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
            sqlite3_bind_double(statement, 2, Date().timeIntervalSince1970)
        }
        run("DELETE FROM user_words WHERE word = ?") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
        }
        // And everything learned about it from typing, or it would come back
        // as a promoted word or a next-word suggestion.
        run("DELETE FROM learned_words WHERE word = ?") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
        }
        run("DELETE FROM learned_bigrams WHERE word = ?1 OR previous = ?1") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
        }
        run("DELETE FROM swipe_lessons WHERE word = ?") { statement in
            sqlite3_bind_text(statement, 1, trimmed, -1, Self.transient)
        }
        exec("COMMIT")
    }

    public func unexcludeWord(_ word: String) {
        run("DELETE FROM excluded_words WHERE word = ?") { statement in
            sqlite3_bind_text(statement, 1, word.lowercased(), -1, Self.transient)
        }
    }

    public func isExcluded(_ word: String) -> Bool {
        !query("SELECT 1 FROM excluded_words WHERE word = ?", bind: { statement in
            sqlite3_bind_text(statement, 1, word.lowercased(), -1, Self.transient)
        }, row: { _ in true }).isEmpty
    }

    // MARK: - Learned from typing (see PersonalModel)

    /// Caps on what is kept; the least used rows go first.
    public static let learnedWordLimit = 20_000
    public static let learnedBigramLimit = 50_000

    /// Add finished words (each with the word finished before it, if any) to
    /// the learned counts, in one transaction.
    public func recordUsage(_ events: [(word: String, previous: String?)]) {
        guard !events.isEmpty else { return }
        let now = Date().timeIntervalSince1970
        exec("BEGIN")
        for event in events {
            run("""
            INSERT INTO learned_words (word, count, last_used) VALUES (?1, 1, ?2)
            ON CONFLICT(word) DO UPDATE SET count = count + 1, last_used = ?2
            """) { statement in
                sqlite3_bind_text(statement, 1, event.word, -1, Self.transient)
                sqlite3_bind_double(statement, 2, now)
            }
            guard let previous = event.previous else { continue }
            run("""
            INSERT INTO learned_bigrams (previous, word, count, last_used) VALUES (?1, ?2, 1, ?3)
            ON CONFLICT(previous, word) DO UPDATE SET count = count + 1, last_used = ?3
            """) { statement in
                sqlite3_bind_text(statement, 1, previous, -1, Self.transient)
                sqlite3_bind_text(statement, 2, event.word, -1, Self.transient)
                sqlite3_bind_double(statement, 3, now)
            }
        }
        prune("learned_words", limit: Self.learnedWordLimit)
        prune("learned_bigrams", limit: Self.learnedBigramLimit)
        exec("COMMIT")
    }

    func prune(_ table: String, limit: Int) {
        let rows = query("SELECT COUNT(*) FROM \(table)") { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
        guard rows > limit else { return }
        exec("""
        DELETE FROM \(table) WHERE rowid IN (
            SELECT rowid FROM \(table) ORDER BY count ASC, last_used ASC LIMIT \(rows - limit)
        )
        """)
    }

    /// Most used learned words, most used first.
    public func learnedWords(limit: Int) -> [(word: String, count: Int)] {
        query("SELECT word, count FROM learned_words ORDER BY count DESC LIMIT ?",
              bind: { sqlite3_bind_int64($0, 1, Int64(limit)) }) { statement in
            (String(cString: sqlite3_column_text(statement, 0)), Int(sqlite3_column_int64(statement, 1)))
        }
    }

    /// Most used learned word pairs, most used first.
    public func learnedBigrams(limit: Int) -> [(previous: String, word: String, count: Int)] {
        query("SELECT previous, word, count FROM learned_bigrams ORDER BY count DESC LIMIT ?",
              bind: { sqlite3_bind_int64($0, 1, Int64(limit)) }) { statement in
            (String(cString: sqlite3_column_text(statement, 0)),
             String(cString: sqlite3_column_text(statement, 1)),
             Int(sqlite3_column_int64(statement, 2)))
        }
    }

    /// Whether there is anything for `clearLearned` to forget.
    public func hasLearned() -> Bool {
        learnedWordCount() > 0 || !swipeLessons(limit: 1).isEmpty
    }

    public func learnedWordCount() -> Int {
        query("SELECT COUNT(*) FROM learned_words") { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
    }

    /// Forget everything learned from typing and swiping (the app's reset
    /// button).
    public func clearLearned() {
        exec("BEGIN; DELETE FROM learned_words; DELETE FROM learned_bigrams; DELETE FROM swipe_lessons; COMMIT;")
    }

    // MARK: - Corrected swipes (see SwipeMemory)

    /// The most recently used lessons, newest first.
    public func swipeLessons(limit: Int = SwipeMemory.limit) -> [SwipeMemory.Lesson] {
        query("SELECT id, word, path, count FROM swipe_lessons ORDER BY last_used DESC LIMIT ?",
              bind: { sqlite3_bind_int64($0, 1, Int64(limit)) }) { statement -> SwipeMemory.Lesson? in
            guard let id = UUID(uuidString: String(cString: sqlite3_column_text(statement, 0))),
                  let blob = sqlite3_column_blob(statement, 2) else { return nil }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(statement, 2)))
            guard data.count == SwipeMemory.pointCount * 2 * MemoryLayout<Float>.stride else { return nil }
            let path = data.withUnsafeBytes { raw in
                (0..<SwipeMemory.pointCount * 2).map {
                    raw.loadUnaligned(fromByteOffset: $0 * MemoryLayout<Float>.stride, as: Float.self)
                }
            }
            return .init(id: id, word: String(cString: sqlite3_column_text(statement, 1)),
                         path: path, count: Int(sqlite3_column_int64(statement, 3)))
        }.compactMap { $0 }
    }

    public func record(_ change: SwipeMemory.Change) {
        switch change {
        case .deleted(let id):
            run("DELETE FROM swipe_lessons WHERE id = ?") { statement in
                sqlite3_bind_text(statement, 1, id.uuidString, -1, Self.transient)
            }
        case .saved(let lesson):
            let path = lesson.path.withUnsafeBytes { Data($0) }
            run("""
            INSERT OR REPLACE INTO swipe_lessons (id, word, path, count, last_used) VALUES (?, ?, ?, ?, ?)
            """) { statement in
                sqlite3_bind_text(statement, 1, lesson.id.uuidString, -1, Self.transient)
                sqlite3_bind_text(statement, 2, lesson.word, -1, Self.transient)
                _ = path.withUnsafeBytes {
                    sqlite3_bind_blob(statement, 3, $0.baseAddress, Int32($0.count), Self.transient)
                }
                sqlite3_bind_int64(statement, 4, Int64(lesson.count))
                sqlite3_bind_double(statement, 5, Date().timeIntervalSince1970)
            }
        }
    }

    // MARK: - Shortcuts

    public func shortcuts() -> [(trigger: String, expansion: String)] {
        query("SELECT trigger, expansion FROM shortcuts ORDER BY trigger") { statement in
            (String(cString: sqlite3_column_text(statement, 0)),
             String(cString: sqlite3_column_text(statement, 1)))
        }
    }

    public func shortcutMap() -> [String: String] {
        Dictionary(uniqueKeysWithValues: shortcuts())
    }

    public func setShortcut(trigger: String, expansion: String) {
        let t = trigger.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let e = expansion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" "), !e.isEmpty else { return }
        run("INSERT OR REPLACE INTO shortcuts (trigger, expansion, created_at) VALUES (?, ?, ?)") { statement in
            sqlite3_bind_text(statement, 1, t, -1, Self.transient)
            sqlite3_bind_text(statement, 2, e, -1, Self.transient)
            sqlite3_bind_double(statement, 3, Date().timeIntervalSince1970)
        }
    }

    public func removeShortcut(trigger: String) {
        run("DELETE FROM shortcuts WHERE trigger = ?") { statement in
            sqlite3_bind_text(statement, 1, trigger.lowercased(), -1, Self.transient)
        }
    }

    // MARK: - SQLite helpers

    @discardableResult
    func run(_ sql: String, bind: (OpaquePointer?) -> Void) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        return sqlite3_step(statement) == SQLITE_DONE
    }

    func query<Row>(
        _ sql: String,
        bind: (OpaquePointer?) -> Void = { _ in },
        row: (OpaquePointer?) -> Row
    ) -> [Row] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        var rows: [Row] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append(row(statement))
        }
        return rows
    }
}
