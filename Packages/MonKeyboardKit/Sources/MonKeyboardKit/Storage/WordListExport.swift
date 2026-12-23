import Foundation

/// The user's changes to the dictionary as a file they can send: what they
/// added and what they took out are the best corrections the shipped word
/// list gets. `tools/import_words.py` reads it.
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
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonKeyboard-words-\(Self.day(now)).tsv")
        try Data(wordListTSV().utf8).write(to: url, options: .atomic)
        return url
    }

    private static func day(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
