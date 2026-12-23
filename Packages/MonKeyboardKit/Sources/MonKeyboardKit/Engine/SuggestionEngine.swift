import Foundation

/// A correction/completion candidate for the suggestion bar.
public struct Suggestion: Equatable, Sendable {
    public let text: String
    /// Whether this candidate would be applied automatically on space/punctuation.
    public let isAutocorrect: Bool
    /// True when this is the user's literal typed text (the slot a tap learns).
    public let isLiteral: Bool
    /// Render with quotation marks. Set on the literal only when the typed word
    /// isn't in any dictionary — iOS's "keep what I typed" signal. A known word
    /// shows unquoted, since it needs no such reassurance.
    public let isQuoted: Bool
    /// Two words the user ran together, offered apart (сайнбайна → сайн байна).
    /// Not a dictionary entry of its own: neither removed nor learned as one.
    /// A shortcut's expansion can hold spaces too, and is not this.
    public let restoresMissedSpace: Bool

    /// Whether holding this suggestion may offer to remove the word from the
    /// dictionary. The test is "is this a dictionary word", not "is this a
    /// candidate slot": the literal is quoted exactly when the typed word is
    /// UNKNOWN, so an *unquoted* literal is itself a dictionary entry — and
    /// that is how a dictionary typo gets noticed in the first place. Typing
    /// бөйна shows it unquoted in the literal slot, which is the tell that it
    /// should not be in the dictionary at all.
    public var isRemovable: Bool { !text.isEmpty && !isQuoted && !restoresMissedSpace }

    public init(
        text: String,
        isAutocorrect: Bool = false,
        isLiteral: Bool = false,
        isQuoted: Bool = false,
        restoresMissedSpace: Bool = false
    ) {
        self.text = text
        self.isAutocorrect = isAutocorrect
        self.isLiteral = isLiteral
        self.isQuoted = isQuoted
        self.restoresMissedSpace = restoresMissedSpace
    }
}

/// The prediction & autocorrection engine interface.
///
/// M2 will provide the real implementation (mmap'd dictionary + SymSpell index).
/// The keyboard UI is written against this protocol so M1 can proceed with a stub.
public protocol SuggestionEngine: Sendable {
    /// Candidates for the word currently being composed, best first, max 3.
    /// `context` holds the preceding words of the sentence (oldest first,
    /// at most a few) for context-aware ranking; empty at sentence start.
    func suggestions(forCurrentWord word: String, context: [String]) -> [Suggestion]

    /// Whether `word` exists in any dictionary (bundled or user).
    func contains(_ word: String) -> Bool
}

extension SuggestionEngine {
    /// Context-free convenience, used by tests and callers without a proxy.
    public func suggestions(forCurrentWord word: String) -> [Suggestion] {
        suggestions(forCurrentWord: word, context: [])
    }
}

/// M0/M1 placeholder engine: no suggestions, everything is a known word.
public struct NoopSuggestionEngine: SuggestionEngine {
    public init() {}

    public func suggestions(forCurrentWord word: String, context: [String]) -> [Suggestion] { [] }
    public func contains(_ word: String) -> Bool { true }
}
