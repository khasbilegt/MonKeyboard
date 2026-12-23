import Foundation

/// The user's changes to the dictionary as a file they can send: what they
/// added and what they took out are the best corrections the shipped word
/// list gets. `tools/import_words.py` reads it. Shortcuts go in their own file.
extension UserStore {

    /// `added|removed <tab> word <tab> yyyy-mm-dd` lines under a header, each
    /// list newest first.
    public func wordListTSV() -> String {
        let lines = [("added", "user_words"), ("removed", "excluded_words")].flatMap { list, table in
            datedWords(in: table).map { "\(list)\t\($0.word)\t\(Self.day($0.date))" }
        }
        return (["list\tword\tdate"] + lines).joined(separator: "\n") + "\n"
    }

    /// The list as a file in the temporary directory, ready to share.
    public func writeWordList(now: Date = Date()) throws -> URL {
        try Self.write(wordListTSV(), named: "words", now: now)
    }

    /// The shortcuts as tab-separated text, one per line. An expansion may hold
    /// line breaks or tabs; they are written as `\n` and `\t` to stay on its line.
    public func shortcutListTSV() -> String {
        let rows = shortcuts().map { [$0.trigger, $0.expansion].map(Self.escaped).joined(separator: "\t") }
        return (["shortcut\ttext"] + rows).joined(separator: "\n") + "\n"
    }

    /// The shortcuts as a file in the temporary directory, ready to share.
    public func writeShortcutList(now: Date = Date()) throws -> URL {
        try Self.write(shortcutListTSV(), named: "shortcuts", now: now)
    }

    private static func write(_ text: String, named name: String, now: Date) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonKeyboard-\(name)-\(day(now)).tsv")
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
    }

    private static func day(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
