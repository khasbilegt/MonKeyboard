import Foundation
import SQLite3

/// User data shared between app and keyboard: personal words and text
/// shortcuts. Plain SQLite (no Core Data — the keyboard's launch path must
/// stay lean). Not thread-safe by design: the app uses it from the main
/// actor; the keyboard takes immutable snapshots at appearance time.
public final class UserStore {

    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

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
        """)
        resolveWordsInBothLists()
    }

    /// A word is either the user's or removed, never both. Stores written
    /// before that rule could hold a word in both lists (a tapped-in word
    /// later removed with a long press stayed in Миний үгс); the later of
    /// the two actions wins.
    private func resolveWordsInBothLists() {
        exec("""
        BEGIN;
        DELETE FROM user_words WHERE word IN (
            SELECT u.word FROM user_words u JOIN excluded_words e ON e.word = u.word
            WHERE e.created_at >= u.created_at
        );
        DELETE FROM excluded_words WHERE word IN (
            SELECT e.word FROM excluded_words e JOIN user_words u ON u.word = e.word
            WHERE u.created_at > e.created_at
        );
        COMMIT;
        """)
    }

    deinit {
        sqlite3_close(db)
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    // MARK: - Words

    public func words() -> [String] {
        query("SELECT word FROM user_words ORDER BY created_at DESC") { statement in
            String(cString: sqlite3_column_text(statement, 0))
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

    private func run(_ sql: String, bind: (OpaquePointer?) -> Void) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        bind(statement)
        sqlite3_step(statement)
    }

    private func query<Row>(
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
