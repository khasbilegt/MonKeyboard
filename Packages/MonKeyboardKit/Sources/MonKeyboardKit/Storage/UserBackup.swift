import Foundation
import SQLite3

/// Everything the user made or taught the keyboard, as one file: words,
/// removed words, shortcuts, what was learned from typing and swiping,
/// settings and swipe recordings. iOS deletes the App Group container along
/// with the app, so this file is what survives an uninstall.
///
/// Restoring merges. Nothing already on the phone is lost, and restoring the
/// same file twice changes nothing the second time.
public struct UserBackup: Codable, Equatable, Sendable {

    /// Raise only for a change an older build must not try to read; a new
    /// optional field does not need it.
    public static let currentVersion = 1

    public struct Word: Codable, Equatable, Sendable {
        public var word: String
        public var date: Date
        public init(word: String, date: Date) { self.word = word; self.date = date }
    }

    public struct Shortcut: Codable, Equatable, Sendable {
        public var trigger: String
        public var expansion: String
        public var date: Date
    }

    /// A learned word, or with `previous` a learned pair.
    public struct Usage: Codable, Equatable, Sendable {
        public var previous: String?
        public var word: String
        public var count: Int
        public var lastUsed: Date
    }

    public struct Lesson: Codable, Equatable, Sendable {
        public var id: UUID
        public var word: String
        public var path: Data
        public var count: Int
        public var lastUsed: Date
    }

    public var version = UserBackup.currentVersion
    public var createdAt: Date
    /// The device's name for itself ("iPhone"), to tell backups apart.
    public var device = ""
    public var build = ""

    public var words: [Word] = []
    public var removedWords: [Word] = []
    public var shortcuts: [Shortcut] = []
    public var learnedWords: [Usage] = []
    public var learnedPairs: [Usage] = []
    public var swipeLessons: [Lesson] = []
    /// Property lists, by key: the App Group's settings, and the app's own.
    public var settings: [String: Data] = [:]
    public var appSettings: [String: Data] = [:]
    /// Recording files by name, byte for byte (see SwipeBundle.swift).
    public var recordings: [String: Data] = [:]

    public init(createdAt: Date) { self.createdAt = createdAt }

    public var sessionCount: Int { recordings.keys.count { $0.hasSuffix(".json") } }

    /// Nothing the user would miss. A fresh install looks like this, and must
    /// not be backed up. Settings alone do not count: they are quick to set.
    public var isEmpty: Bool {
        words.isEmpty && removedWords.isEmpty && shortcuts.isEmpty && learnedWords.isEmpty
            && learnedPairs.isEmpty && swipeLessons.isEmpty && recordings.isEmpty
    }

    /// Same contents, whenever and by whichever build they were captured.
    public func hasSameContents(as other: UserBackup) -> Bool {
        var mine = self
        mine.createdAt = other.createdAt
        mine.device = other.device
        mine.build = other.build
        return mine == other
    }

    // MARK: File format

    public static let fileExtension = "mkbackup"

    public enum ReadError: Error, Equatable {
        /// With what tells a cut-off copy from a wrong file: its size, and how
        /// far reading got.
        case notABackup(bytes: Int, failedAt: Step)
        /// Written by a later build in a way this one cannot read.
        case newerVersion

        public enum Step: String, Sendable { case inflating, header, contents }
    }

    /// JSON, deflated: recordings are text and shrink to a fraction.
    public func fileData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try (encoder.encode(self) as NSData).compressed(using: .zlib) as Data
    }

    public init(fileData: Data) throws {
        guard let json = try? (fileData as NSData).decompressed(using: .zlib) as Data else {
            throw ReadError.notABackup(bytes: fileData.count, failedAt: .inflating)
        }
        struct Header: Decodable { var version: Int }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let header = try? decoder.decode(Header.self, from: json) else {
            throw ReadError.notABackup(bytes: fileData.count, failedAt: .header)
        }
        guard header.version <= Self.currentVersion else { throw ReadError.newerVersion }
        guard let backup = try? decoder.decode(UserBackup.self, from: json) else {
            throw ReadError.notABackup(bytes: fileData.count, failedAt: .contents)
        }
        self = backup
    }
}

// MARK: - Capture and restore

extension UserBackup {

    /// App Group settings worth keeping. An explicit list: the rest of the
    /// domain is state about this install (keyboard last seen, a recording
    /// session's current word), wrong on another one. (The learned finger
    /// offset is out of reach: the keyboard keeps it in its own defaults.)
    static let settingsKeys = InputSettings.Keys.all + SwipeTrailStyle.Keys.all + [
        SwipeTrailStyle.Keys.revision, EmojiUserKeywords.defaultsKey, EmojiRecents.defaultsKey,
        TransliterationMap.defaultsKey,
    ]

    public static func capture(
        store: UserStore, settings: UserDefaults?, recordings: SwipeRecordingStore?,
        appSettings: UserDefaults? = nil, appSettingsKeys: [String] = [],
        device: String = "", build: String = "", now: Date = Date()
    ) -> UserBackup {
        var backup = UserBackup(createdAt: now)
        backup.device = device
        backup.build = build
        store.fill(&backup)
        backup.settings = values(settingsKeys, in: settings)
        backup.appSettings = values(appSettingsKeys, in: appSettings)
        for url in recordings?.exportURLs() ?? [] {
            backup.recordings[url.lastPathComponent] = try? Data(contentsOf: url)
        }
        return backup
    }

    public enum RestoreError: Error { case storeUnavailable }

    public func restore(
        to store: UserStore, settings defaults: UserDefaults?, recordings recordingStore: SwipeRecordingStore?,
        appSettings appDefaults: UserDefaults? = nil, appSettingsKeys: [String] = []
    ) throws {
        guard store.merge(self) else { throw RestoreError.storeUnavailable }
        if let recordingStore, !recordings.isEmpty {
            let manager = FileManager.default
            let folder = manager.temporaryDirectory.appendingPathComponent("restore-\(UUID().uuidString)")
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? manager.removeItem(at: folder) }
            // The names come from a file someone may have altered; `merge`
            // ignores any that is not a recording's, but one with a path in
            // it must not get that far.
            for (name, data) in recordings where !name.contains("/") && !name.hasPrefix(".") {
                try data.write(to: folder.appendingPathComponent(name))
            }
            try recordingStore.merge(contentsOf: folder)
        }
        Self.set(settings, allowing: Self.settingsKeys, in: defaults)
        Self.set(appSettings, allowing: appSettingsKeys, in: appDefaults)
    }

    private static func values(_ keys: [String], in defaults: UserDefaults?) -> [String: Data] {
        guard let defaults else { return [:] }
        return keys.reduce(into: [:]) { result, key in
            guard let value = defaults.object(forKey: key) else { return }
            result[key] = try? PropertyListSerialization.data(fromPropertyList: [value], format: .xml, options: 0)
        }
    }

    private static func set(_ values: [String: Data], allowing keys: [String], in defaults: UserDefaults?) {
        for (key, data) in values where keys.contains(key) {
            let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [Any]
            if let value = list?.first { defaults?.set(value, forKey: key) }
        }
    }
}

extension UserStore {

    fileprivate func fill(_ backup: inout UserBackup) {
        // One read transaction, so a keyboard writing meanwhile cannot leave
        // half of a change in the backup.
        exec("BEGIN")
        defer { exec("COMMIT") }
        backup.words = datedWords(in: "user_words").map { .init(word: $0.word, date: $0.date) }
        backup.removedWords = datedWords(in: "excluded_words").map { .init(word: $0.word, date: $0.date) }
        backup.shortcuts = query("SELECT trigger, expansion, created_at FROM shortcuts ORDER BY trigger") {
            .init(trigger: text($0, 0), expansion: text($0, 1), date: date($0, 2))
        }
        backup.learnedWords = query("SELECT word, count, last_used FROM learned_words ORDER BY word") {
            .init(word: text($0, 0), count: Int(sqlite3_column_int64($0, 1)), lastUsed: date($0, 2))
        }
        backup.learnedPairs = query("""
        SELECT previous, word, count, last_used FROM learned_bigrams ORDER BY previous, word
        """) {
            .init(previous: text($0, 0), word: text($0, 1),
                  count: Int(sqlite3_column_int64($0, 2)), lastUsed: date($0, 3))
        }
        backup.swipeLessons = query("""
        SELECT id, word, path, count, last_used FROM swipe_lessons ORDER BY id
        """) { row -> UserBackup.Lesson? in
            guard let id = UUID(uuidString: text(row, 0)), let blob = sqlite3_column_blob(row, 2) else { return nil }
            return .init(id: id, word: text(row, 1),
                         path: Data(bytes: blob, count: Int(sqlite3_column_bytes(row, 2))),
                         count: Int(sqlite3_column_int64(row, 3)), lastUsed: date(row, 4))
        }.compactMap { $0 }
    }

    /// Add the backup's rows to what is here. Where both have a row, the later
    /// edit or the higher count stands; a word added on one side and removed
    /// on the other goes by the later of the two.
    fileprivate func merge(_ backup: UserBackup) -> Bool {
        transaction {
            var ok = true
            for (table, words) in [("user_words", backup.words), ("excluded_words", backup.removedWords)] {
                for entry in words {
                    let word = entry.word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard !word.isEmpty, !word.contains(" ") else { continue }
                    ok = run("""
                    INSERT INTO \(table) (word, created_at) VALUES (?1, ?2)
                    ON CONFLICT(word) DO UPDATE SET created_at = max(created_at, ?2)
                    """) { bind($0, 1, word); bind($0, 2, entry.date) } && ok
                }
            }
            for entry in backup.shortcuts {
                ok = run("""
                INSERT INTO shortcuts (trigger, expansion, created_at) VALUES (?1, ?2, ?3)
                ON CONFLICT(trigger) DO UPDATE SET expansion = ?2, created_at = ?3 WHERE created_at < ?3
                """) { bind($0, 1, entry.trigger); bind($0, 2, entry.expansion); bind($0, 3, entry.date) } && ok
            }
            for entry in backup.learnedWords {
                ok = run("""
                INSERT INTO learned_words (word, count, last_used) VALUES (?1, ?2, ?3)
                ON CONFLICT(word) DO UPDATE SET count = max(count, ?2), last_used = max(last_used, ?3)
                """) {
                    bind($0, 1, entry.word)
                    sqlite3_bind_int64($0, 2, Int64(entry.count))
                    bind($0, 3, entry.lastUsed)
                } && ok
            }
            for entry in backup.learnedPairs {
                guard let previous = entry.previous else { continue }
                ok = run("""
                INSERT INTO learned_bigrams (previous, word, count, last_used) VALUES (?1, ?2, ?3, ?4)
                ON CONFLICT(previous, word) DO UPDATE SET count = max(count, ?3), last_used = max(last_used, ?4)
                """) {
                    bind($0, 1, previous)
                    bind($0, 2, entry.word)
                    sqlite3_bind_int64($0, 3, Int64(entry.count))
                    bind($0, 4, entry.lastUsed)
                } && ok
            }
            for entry in backup.swipeLessons {
                ok = run("""
                INSERT INTO swipe_lessons (id, word, path, count, last_used) VALUES (?1, ?2, ?3, ?4, ?5)
                ON CONFLICT(id) DO UPDATE SET word = ?2, path = ?3, count = ?4, last_used = ?5
                WHERE last_used < ?5
                """) { statement in
                    bind(statement, 1, entry.id.uuidString)
                    bind(statement, 2, entry.word)
                    _ = entry.path.withUnsafeBytes {
                        sqlite3_bind_blob(statement, 3, $0.baseAddress, Int32($0.count), Self.transient)
                    }
                    sqlite3_bind_int64(statement, 4, Int64(entry.count))
                    bind(statement, 5, entry.lastUsed)
                } && ok
            }
            // A removed word takes what was learned about it along, exactly as
            // in `excludeWord`: the backup may know it from before the removal.
            ok = exec(Self.wordsInBothListsSQL + """
            DELETE FROM learned_words WHERE word IN (SELECT word FROM excluded_words);
            DELETE FROM learned_bigrams WHERE word IN (SELECT word FROM excluded_words)
                OR previous IN (SELECT word FROM excluded_words);
            DELETE FROM swipe_lessons WHERE word IN (SELECT word FROM excluded_words);
            DELETE FROM swipe_lessons WHERE id NOT IN (
                SELECT id FROM swipe_lessons ORDER BY last_used DESC LIMIT \(SwipeMemory.limit)
            );
            """) && ok
            prune("learned_words", limit: Self.learnedWordLimit)
            prune("learned_bigrams", limit: Self.learnedBigramLimit)
            return ok
        }
    }

    private func text(_ row: OpaquePointer?, _ column: Int32) -> String {
        sqlite3_column_text(row, column).map { String(cString: $0) } ?? ""
    }

    private func date(_ row: OpaquePointer?, _ column: Int32) -> Date {
        Date(timeIntervalSince1970: sqlite3_column_double(row, column))
    }

    private func bind(_ statement: OpaquePointer?, _ index: Int32, _ text: String) {
        sqlite3_bind_text(statement, index, text, -1, Self.transient)
    }

    private func bind(_ statement: OpaquePointer?, _ index: Int32, _ date: Date) {
        sqlite3_bind_double(statement, index, date.timeIntervalSince1970)
    }
}
