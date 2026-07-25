import Foundation

/// Behavior toggles, mirrored from the app's Settings screen via shared defaults.
public struct InputSettings: Equatable, Sendable {
    public var autocorrect: Bool = true
    public var autoCapitalize: Bool = true
    public var doubleSpacePeriod: Bool = true
    public var keySounds: Bool = true
    /// Haptics require Full Access in the extension.
    public var keyHaptics: Bool = true
    /// On-keyboard touch diagnostics overlay (debugging device-only issues).
    public var debugOverlay: Bool = false

    public init() {}

    public enum Keys {
        public static let autocorrect = "settings.autocorrect"
        public static let autoCapitalize = "settings.autoCapitalize"
        public static let doubleSpacePeriod = "settings.doubleSpacePeriod"
        public static let keySounds = "settings.keySounds"
        public static let keyHaptics = "settings.keyHaptics"
        public static let debugOverlay = "settings.debugOverlay"
    }

    /// Read from shared defaults; missing keys keep their defaults (true).
    public static func load(from defaults: UserDefaults?) -> InputSettings {
        var settings = InputSettings()
        guard let defaults else { return settings }
        func flag(_ key: String, _ into: inout Bool) {
            if defaults.object(forKey: key) != nil { into = defaults.bool(forKey: key) }
        }
        flag(Keys.autocorrect, &settings.autocorrect)
        flag(Keys.autoCapitalize, &settings.autoCapitalize)
        flag(Keys.doubleSpacePeriod, &settings.doubleSpacePeriod)
        flag(Keys.keySounds, &settings.keySounds)
        flag(Keys.keyHaptics, &settings.keyHaptics)
        flag(Keys.debugOverlay, &settings.debugOverlay)
        return settings
    }
}

/// Platform-independent input state machine: receives key actions from the
/// keyboard UI, applies iOS-native text behaviors, and drives a `TextProxy`.
///
/// Owns: shift state (incl. auto-shift), layer switching, double-space period,
/// current-word tracking for the suggestion engine. Knows nothing about UIKit.
public final class InputController {

    public private(set) var shiftState: ShiftState = .lowercase
    public private(set) var layer: Layer = .letters
    /// The word currently being composed (up to the cursor).
    public private(set) var currentWord: String = ""

    public var settings: InputSettings
    public var engine: any SuggestionEngine {
        didSet { cachedSuggestions = nil }
    }
    /// Text shortcuts (lowercased trigger → expansion), expanded on space.
    public var shortcuts: [String: String] = [:]
    /// Notifies the UI that shift/layer/suggestions may need re-rendering.
    public var onStateChange: (() -> Void)?
    /// Tapping the quoted literal candidate means "I meant what I typed" —
    /// the host saves it to the user dictionary so it's remembered.
    public var onLearnWord: ((String) -> Void)?

    private let proxy: TextProxy
    /// Set when the last space applied an autocorrection; backspace right
    /// after reverts it (system behavior).
    private var lastAutocorrect: (typed: String, corrected: String)?
    private static let sentenceTerminators: Set<Character> = [".", "!", "?"]
    private static let wordBreakers: Set<Character> = [
        " ", "\n", ".", ",", "!", "?", ":", ";", "(", ")", "\"", "…",
    ]

    public init(
        proxy: TextProxy,
        engine: any SuggestionEngine = NoopSuggestionEngine(),
        settings: InputSettings = InputSettings()
    ) {
        self.proxy = proxy
        self.engine = engine
        self.settings = settings
        synchronize()
    }

    /// Re-derive state from the document context (call on launch and whenever
    /// the host app moves the cursor).
    public func synchronize() {
        let before = proxy.textBeforeCursor ?? ""
        currentWord = Self.trailingWord(of: before)
        applyAutoShiftIfNeeded(context: before)
        onStateChange?()
    }

    /// Engine result for the word it was computed for. Written by the async
    /// pipeline (`acceptComputedSuggestions`) or the getter below; keyed by
    /// word so a stale entry simply misses.
    private var cachedSuggestions: (word: String, list: [Suggestion])?

    /// Suggestion-bar candidates for the current composition. Synchronous:
    /// serves the cache when the async pipeline has already computed this
    /// word (the common case — e.g. autocorrect on space reuses the last
    /// keystroke's result), computes in place otherwise.
    public var suggestions: [Suggestion] {
        if let cached = cachedSuggestions, cached.word == currentWord {
            return styledForShift(cached.list)
        }
        let context = Self.precedingWords(of: proxy.textBeforeCursor ?? "")
        let list = engine.suggestions(forCurrentWord: currentWord, context: context)
        cachedSuggestions = (currentWord, list)
        return styledForShift(list)
    }

    /// The engine query for the current composition, packaged to run off the
    /// main thread: the word it is for, plus a closure safe to call from any
    /// thread. Feed the result back via `acceptComputedSuggestions`.
    public func suggestionComputation() -> (word: String, compute: @Sendable () -> [Suggestion]) {
        let engine = self.engine
        let word = currentWord
        let context = Self.precedingWords(of: proxy.textBeforeCursor ?? "")
        return (word, { engine.suggestions(forCurrentWord: word, context: context) })
    }

    /// Store an asynchronously computed list; ignored if composition moved on.
    public func acceptComputedSuggestions(_ list: [Suggestion], for word: String) {
        guard word == currentWord else { return }
        cachedSuggestions = (word, list)
    }

    /// Empty-composition starters follow the shift key (auto-shift at
    /// sentence starts capitalizes them, as the system keyboard does).
    private func styledForShift(_ list: [Suggestion]) -> [Suggestion] {
        guard currentWord.isEmpty, shiftState.isUppercased else { return list }
        return list.map {
            Suggestion(text: $0.text.prefix(1).uppercased() + $0.text.dropFirst())
        }
    }

    // MARK: - Key handling

    public func handle(_ action: Key.Action) {
        if action != .backspace {
            lastAutocorrect = nil // handleSpace re-sets it when it corrects
        }
        switch action {
        case .input(let text):
            insertLetter(text)
        case .space:
            handleSpace()
        case .backspace:
            handleBackspace()
        case .return:
            proxy.insertText("\n")
            currentWord = ""
            applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
        case .shift:
            toggleShift()
        case .switchLayer(let target):
            layer = target
        case .nextKeyboard:
            break // handled by the UI layer (UIKit API)
        }
        onStateChange?()
    }

    /// Double-tap on shift engages caps lock (UI detects the double tap).
    public func engageCapsLock() {
        shiftState = .capsLock
        onStateChange?()
    }

    /// Space-bar cursor mode: move the insertion point and re-derive state.
    public func moveCursor(by offset: Int) {
        lastAutocorrect = nil
        proxy.adjustPosition(by: offset)
        synchronize()
    }

    /// Space-bar cursor mode, vertical: move the insertion point by whole
    /// lines, keeping the column where the target line allows (system
    /// trackpad behavior). Works on the newlines visible in the document
    /// context — soft-wrapped visual lines are invisible to extensions.
    public func moveCursor(lines: Int) {
        lastAutocorrect = nil
        let offset = Self.verticalMoveOffset(
            before: proxy.textBeforeCursor ?? "",
            after: proxy.textAfterCursor ?? "",
            lines: lines
        )
        if offset != 0 { proxy.adjustPosition(by: offset) }
        synchronize()
    }

    /// Suggestion-bar tap: replace the current word and append a space,
    /// exactly like tapping a candidate on the system keyboard. Tapping the
    /// literal additionally learns the typed word.
    public func applySuggestion(_ suggestion: Suggestion) {
        lastAutocorrect = nil
        if suggestion.isLiteral, suggestion.text.count >= 2,
           !engine.contains(suggestion.text) {
            onLearnWord?(suggestion.text)
        }
        for _ in 0..<currentWord.count { proxy.deleteBackward() }
        proxy.insertText(suggestion.text + " ")
        currentWord = ""
        applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
        onStateChange?()
    }

    // MARK: - Behaviors

    private func insertLetter(_ text: String) {
        let output = shiftState.isUppercased ? text.uppercased() : text
        proxy.insertText(output)

        if MongolianLayout.alphabet.contains(text.lowercased()) {
            currentWord += output
        } else {
            currentWord = "" // punctuation and digits break composition
        }
        if shiftState == .shifted {
            shiftState = .lowercase
        }
    }

    private func handleSpace() {
        // Shortcuts expand first and win over autocorrect (system behavior).
        if !currentWord.isEmpty,
           let expansion = shortcuts[currentWord.lowercased()] {
            let typed = currentWord
            for _ in 0..<typed.count { proxy.deleteBackward() }
            proxy.insertText(expansion + " ")
            lastAutocorrect = (typed: typed, corrected: expansion)
            currentWord = ""
            applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
            return
        }
        if settings.autocorrect,
           !currentWord.isEmpty,
           let correction = suggestions.first(where: { $0.isAutocorrect }),
           correction.text != currentWord {
            let typed = currentWord
            for _ in 0..<typed.count { proxy.deleteBackward() }
            proxy.insertText(correction.text + " ")
            lastAutocorrect = (typed: typed, corrected: correction.text)
            currentWord = ""
            applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
            return
        }
        if settings.doubleSpacePeriod,
           let before = proxy.textBeforeCursor,
           before.hasSuffix(" "),
           before.count >= 2,
           let beforeSpace = before.dropLast().last,
           beforeSpace.isLetter || beforeSpace.isNumber {
            proxy.deleteBackward()
            proxy.insertText(". ")
        } else {
            proxy.insertText(" ")
        }
        currentWord = ""
        applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
    }

    private func handleBackspace() {
        // Backspace immediately after an autocorrect reverts to the typed
        // word (removes "corrected " and restores the original).
        if let revert = lastAutocorrect {
            lastAutocorrect = nil
            for _ in 0..<(revert.corrected.count + 1) { proxy.deleteBackward() }
            proxy.insertText(revert.typed)
            currentWord = revert.typed
            return
        }
        proxy.deleteBackward()
        if !currentWord.isEmpty {
            currentWord.removeLast()
        } else {
            currentWord = Self.trailingWord(of: proxy.textBeforeCursor ?? "")
        }
    }

    private func toggleShift() {
        switch shiftState {
        case .lowercase: shiftState = .shifted
        case .shifted: shiftState = .lowercase
        case .capsLock: shiftState = .lowercase
        }
    }

    private func applyAutoShiftIfNeeded(context: String) {
        guard settings.autoCapitalize, shiftState != .capsLock else { return }
        shiftState = Self.wantsAutoShift(context: context) ? .shifted : .lowercase
    }

    // MARK: - Context analysis

    /// Sentence start: empty document, after a newline, or after ". ", "! ", "? ".
    static func wantsAutoShift(context: String) -> Bool {
        let trimmedOfSpaces = context.reversed().drop { $0 == " " }
        guard let last = trimmedOfSpaces.first else {
            // Only spaces (or nothing) before the cursor → document start.
            return true
        }
        if last == "\n" { return true }
        // Terminator must be followed by at least one space to count.
        return sentenceTerminators.contains(last) && context.hasSuffix(" ")
    }

    /// Character offset that moves the cursor `lines` lines up (negative) or
    /// down (positive), preserving the starting column where the target line
    /// is long enough. Hitting the first/last visible line clamps to its
    /// start/end (the system's behavior at document edges). Pure so the
    /// whole gesture step computes from one context snapshot — the real
    /// proxy's context updates lag adjustPosition, so per-line re-reads
    /// would act on stale text.
    static func verticalMoveOffset(before: String, after: String, lines: Int) -> Int {
        guard lines != 0 else { return 0 }
        let chars = Array(before + after)
        let start = before.count
        var index = start

        var lineStart = index
        while lineStart > 0, chars[lineStart - 1] != "\n" { lineStart -= 1 }
        let column = index - lineStart

        func lineEnd(from position: Int) -> Int {
            var end = position
            while end < chars.count, chars[end] != "\n" { end += 1 }
            return end
        }

        for _ in 0..<abs(lines) {
            if lines < 0 {
                if lineStart == 0 { // first visible line: clamp to its start
                    index = 0
                    break
                }
                var previousStart = lineStart - 1
                while previousStart > 0, chars[previousStart - 1] != "\n" { previousStart -= 1 }
                index = min(previousStart + column, lineStart - 1)
                lineStart = previousStart
            } else {
                let end = lineEnd(from: index)
                if end == chars.count { // last visible line: clamp to its end
                    index = end
                    break
                }
                let nextStart = end + 1
                index = min(nextStart + column, lineEnd(from: nextStart))
                lineStart = nextStart
            }
        }
        return index - start
    }

    static func trailingWord(of context: String) -> String {
        var word = ""
        for ch in context.reversed() {
            if wordBreakers.contains(ch) { break }
            word.append(ch)
        }
        return String(word.reversed())
    }

    /// The words preceding the current composition within the same sentence
    /// (oldest first, at most two) — the context-ranking trigram's window.
    /// Sentence-ending punctuation or a newline resets it; the proxy's
    /// truncated context therefore degrades gracefully to sentence start.
    static func precedingWords(of context: String) -> [String] {
        var words: [String] = []
        var word = ""
        var sawCurrentWordBoundary = false
        scan: for ch in context.reversed() {
            switch ch {
            case ".", "!", "?", "…", "\n", ":", ";":
                break scan
            case let c where wordBreakers.contains(c):
                if !word.isEmpty {
                    if sawCurrentWordBoundary {
                        words.append(String(word.reversed()).lowercased())
                        if words.count == 2 { break scan }
                    }
                    word = ""
                }
                sawCurrentWordBoundary = true
            default:
                if !sawCurrentWordBoundary { continue }  // still inside current word
                word.append(ch)
            }
        }
        if !word.isEmpty, sawCurrentWordBoundary, words.count < 2 {
            words.append(String(word.reversed()).lowercased())
        }
        return words.reversed()
    }
}
