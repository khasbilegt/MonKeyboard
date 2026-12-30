import Foundation

/// Turns the recogniser's events (tinyasr's JSON, see its `tinyasr.h`) into
/// text to write and text to show.
///
/// `commit` brings words that are final and only ever appended; `partial`
/// brings the words not final yet, replacing the previous ones.
public struct VoiceTranscript: Sendable {

    public struct Update: Equatable, Sendable {
        /// Words that are now certain, to be written once.
        public var final: String
        /// The words still being recognised, all of them, replacing the last.
        public var partial: String

        public init(final: String = "", partial: String = "") {
            self.final = final
            self.partial = partial
        }
    }

    private struct Word: Decodable {
        let text: String
        /// Written against the previous word: a line break, or a piece of a
        /// language that has no spaces.
        let join: Bool?
    }

    private struct Event: Decodable {
        let type: String
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    private var partial = ""

    public init() {}

    /// Nil when the events change nothing that is shown.
    public mutating func apply(_ json: String) -> Update? {
        guard let events = try? JSONDecoder().decode([Event].self, from: Data(json.utf8)) else { return nil }
        var final = ""
        let before = partial
        for event in events {
            switch event.type {
            case "commit":
                final = Self.join(event.words ?? [], after: final)
                partial = "" // what was open is among the words just committed
            case "partial":
                partial = Self.join((event.open ?? []) + (event.tail ?? []), after: "")
            default:
                break // "eou": the end of a sentence, already in its punctuation
            }
        }
        guard !final.isEmpty || partial != before else { return nil }
        return Update(final: final, partial: partial)
    }

    private static func join(_ words: [Word], after text: String) -> String {
        words.reduce(into: text) { text, word in
            if !text.isEmpty, word.join != true { text += " " }
            text += word.text
        }
    }
}
