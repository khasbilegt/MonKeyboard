import Foundation

/// One of the user's lists as a file they can send. What they added and what
/// they took out are the best corrections the shipped word list gets:
/// `tools/import_words.py` reads both of those files.
public enum SharedList: String, Sendable {
    case added = "added-words"
    case removed = "removed-words"
    case shortcuts
}

extension UserStore {

    /// Tab-separated text under a header. Words: `added|removed`, word and
    /// yyyy-mm-dd, newest first. Shortcuts: shortcut and text, where line
    /// breaks and tabs are written as `\n` and `\t` to stay on one line.
    public func tsv(of list: SharedList) -> String {
        let lines = switch list {
        case .added: ["list\tword\tdate"] + wordRows("added", table: "user_words")
        case .removed: ["list\tword\tdate"] + wordRows("removed", table: "excluded_words")
        case .shortcuts:
            ["shortcut\ttext"] + shortcuts().map { "\(Self.escaped($0.trigger))\t\(Self.escaped($0.expansion))" }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The list as a file in the temporary directory, ready to share.
    public func writeFile(of list: SharedList, now: Date = Date()) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MonKeyboard-\(list.rawValue)-\(Self.day(now)).tsv")
        try Data(tsv(of: list).utf8).write(to: url, options: .atomic)
        return url
    }

    private func wordRows(_ action: String, table: String) -> [String] {
        datedWords(in: table).map { "\(action)\t\($0.word)\t\(Self.day($0.date))" }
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
