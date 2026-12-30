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
    /// Swipe (word-gesture) typing. On by default: a fresh
    /// install gets it, and so does anyone who never touched the toggle;
    /// only an explicit "off" in shared defaults keeps it off.
    public var swipeTyping: Bool = true
    /// Keep a swipe on-device when the user corrects it (tapping an alternative
    /// in the bar, or deleting the word whole and entering another). Training
    /// data for the decoder; off by default, never leaves the phone.
    public var swipeRecordCorrections: Bool = false
    /// Which letter layer the keyboard shows. Latin means transliterated
    /// input: Latin letters compose a word that commits as Cyrillic.
    public var inputMode: InputMode = .cyrillic
    /// Latin mode: show the best Cyrillic reading in the composing word
    /// instead of the Latin letters as typed. The two feels under test.
    public var latinLiveCyrillic: Bool = false
    /// Latin mode: compose in the host's marked (provisional) text. Off
    /// falls back to writing the letters and replacing them on commit, for
    /// fields that ignore marked text.
    public var latinMarkedText: Bool = true
    /// Learn from what the user types (PersonalModel): their frequent words
    /// rank higher, their own next words come first, and an unknown word
    /// they keep typing stops being corrected. On-device only.
    public var learnFromTyping: Bool = true
    /// Show the microphone key and type what is said (`VoiceRecognizer`).
    /// Needs Full Access, and the microphone permission the app asks for.
    public var voiceTyping: Bool = true

    public init() {}

    public enum Keys {
        public static let autocorrect = "settings.autocorrect"
        public static let autoCapitalize = "settings.autoCapitalize"
        public static let doubleSpacePeriod = "settings.doubleSpacePeriod"
        public static let keySounds = "settings.keySounds"
        public static let keyHaptics = "settings.keyHaptics"
        public static let debugOverlay = "settings.debugOverlay"
        public static let swipeTyping = "settings.swipeTyping"
        public static let swipeRecordCorrections = "settings.swipeRecordCorrections"
        public static let inputMode = "settings.inputMode"
        public static let latinLiveCyrillic = "settings.latinLiveCyrillic"
        public static let latinMarkedText = "settings.latinMarkedText"
        public static let learnFromTyping = "settings.learnFromTyping"
        public static let voiceTyping = "settings.voiceTyping"

        /// Everything above: what a backup carries.
        static let all = [autocorrect, autoCapitalize, doubleSpacePeriod, keySounds, keyHaptics,
                          debugOverlay, swipeTyping, swipeRecordCorrections, inputMode,
                          latinLiveCyrillic, latinMarkedText, learnFromTyping, voiceTyping]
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
        flag(Keys.swipeTyping, &settings.swipeTyping)
        flag(Keys.swipeRecordCorrections, &settings.swipeRecordCorrections)
        flag(Keys.latinLiveCyrillic, &settings.latinLiveCyrillic)
        flag(Keys.latinMarkedText, &settings.latinMarkedText)
        flag(Keys.learnFromTyping, &settings.learnFromTyping)
        flag(Keys.voiceTyping, &settings.voiceTyping)
        if let raw = defaults.string(forKey: Keys.inputMode),
           let mode = InputMode(rawValue: raw) {
            settings.inputMode = mode
        }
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
    public private(set) var currentWord: String = "" {
        // Any other word is a new decision (see `revertedWord`).
        didSet { if currentWord != revertedWord { revertedWord = nil } }
    }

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

    /// How a word came to be finished, for observers.
    public enum WordCommitSource: Sendable {
        /// Letters typed (or autocorrected) and ended with space or return.
        case typed
        /// A suggestion-bar tap.
        case suggestion
        /// A swipe.
        case gesture
    }
    /// Observation only — fired when a word the user *composed* in this
    /// keyboard session is finished. A space after a word that was merely under
    /// the caret (re-derived from the document, e.g. the word a whole-word
    /// delete leaves behind) does not count: nothing was composed.
    public var onWordCommitted: ((String, WordCommitSource) -> Void)?
    /// A word was finished, with the word finished right before it in the
    /// same sentence (nil at a sentence start). Feeds on-device learning
    /// (PersonalModel); fires wherever `onWordCommitted` does, and also for a
    /// word ended by punctuation. A swiped or autocorrected word is reported
    /// only once it stands — at the next key, swipe or caret move — so one the
    /// user takes back is never learned.
    public var onWordFinished: ((_ word: String, _ previous: String?) -> Void)?
    /// Whether the field being typed in is one to learn from. Asked when a word
    /// is finished: by the time a held word is reported, the focus may be in
    /// another field.
    public var mayLearn: () -> Bool = { true }
    /// Observation only — a swiped word was removed whole by backspace.
    public var onGestureDeleted: ((String) -> Void)?
    /// Observation only — a swiped word was swapped for one of the bar's
    /// alternatives. The argument is the replacement.
    public var onGestureReplaced: ((String) -> Void)?
    /// Observation only — the next swipe rewrote the previous swiped word
    /// (post-correction). Arguments: the old and new word, as cased on screen.
    public var onGestureRevised: ((String, String) -> Void)?
    /// The user told the keyboard what a swipe really was: the word it wrote,
    /// and the one they entered in its place (see `beginCorrectingGesture`).
    public var onGestureCorrected: ((_ swiped: String, _ meant: String) -> Void)?
    /// Observation only — a space the keyboard never received was put back
    /// (сайнбайна → сайн байна): true when written, false when the user took
    /// it back with backspace.
    public var onMissedSpace: ((_ restored: Bool) -> Void)?
    /// Letters inserted into the current composition by this controller, so
    /// `onWordCommitted` can tell a composed word from one under the caret.
    private var composedLetters = 0

    private let proxy: TextProxy
    /// Set when the last key applied an autocorrection or shortcut, with what
    /// that key wrote after it (a space or a mark); backspace right after
    /// reverts it (system behavior).
    private var lastAutocorrect: (typed: String, corrected: String, trailing: String, restoredSpace: Bool)?
    /// A word whose correction the user just reverted. It stands as typed: the
    /// next space must not apply the same correction again.
    private var revertedWord: String?
    /// Finished words that one backspace or bar tap can still take back,
    /// waiting to be reported (see `onWordFinished`): one, or the two a
    /// restored space made.
    private var heldWords: [(word: String, previous: String?)] = []

    // MARK: Voice typing

    /// Speech is being typed. The words still being recognised are shown as
    /// provisional (marked) text at the caret; finished ones are ordinary text.
    public private(set) var isDictating = false
    /// The keyboard was used while speech was being typed, which ends it: the
    /// UI turns the microphone off. What was shown has been kept.
    public var onVoiceInterrupted: (() -> Void)?
    private var voiceShown = ""
    /// Whether the next words need a space before them.
    private var voiceNeedsSpace = false

    // MARK: Latin (transliterated) composition

    /// What the field currently shows for the Latin letters being composed —
    /// provisional (marked) text, or plainly written letters when marked text
    /// is off. Nil when no Latin composition is on screen. The composition
    /// itself is `currentWord`; this is only what was rendered for it, so a
    /// commit knows how much to replace.
    private var latinDisplayed: String?
    /// Where that composition sits: the text before it when it began, and what
    /// was shown before the latest change (a host may report one key late).
    private var latinAnchor = ""
    private var latinPreviouslyDisplayed = ""
    /// When it was last drawn, and whether the field has since said it holds
    /// text: what `latinWasCleared` needs to believe an empty field.
    private var latinDrawnAt: TimeInterval = -.infinity
    private var latinSeenInField = false
    /// A host can report the field as it was before the latest key for about
    /// 0.15 s after it, so an empty field means nothing sooner than this.
    static let staleReportWindow: TimeInterval = 0.3
    private var isLatinMode: Bool { settings.inputMode == .latin }
    private var composingLatin: Bool { latinDisplayed != nil }
    private static let sentenceTerminators: Set<Character> = [".", "!", "?"]
    /// Marks that end a word the way a space does, and so apply its pending
    /// correction. Not digits, hyphens or slashes: those sit inside tokens.
    private static let correctingMarks: Set<Character> = [".", ",", "!", "?", ":", ";", "…"]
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
        // Every provisional change comes back as a text change, and the
        // document context leaves marked text out, as with Latin below.
        if isDictating {
            onStateChange?()
            return
        }
        // While a Latin word is being composed in marked text the host
        // reports every provisional change as a text change — and the
        // document context excludes the marked text, so re-deriving here
        // would wipe the composition on each keystroke. The composition is
        // the truth until it commits.
        if composingLatin {
            if !latinWasCleared(), latinCompositionIsInPlace {
                onStateChange?()
                return
            }
            // The caret left it, or the host took the text: it is ordinary
            // text now, wherever it is, and must not be replayed here.
            latinDisplayed = nil
            if settings.latinMarkedText { proxy.unmarkText() }
        }
        releaseHeldWord()
        gesturePreview = nil
        let before = proxy.textBeforeCursor ?? ""
        if let correcting = gestureCorrection, !correcting.isInPlace(before) { gestureCorrection = nil }
        currentWord = hasSelection ? "" : Self.trailingWord(of: before)
        composedLetters = 0
        // The cursor moved or the selection changed under us, so nothing we were
        // holding about the last word survives: an owed space, a written one, and
        // a swiped word queued for whole-word deletion all belong to a position
        // the caret has left. Keeping them let a selection + backspace fire the
        // gesture's multi-character delete and eat text either side.
        endGestureAlternatives()
        pendingSpace = false
        autoSpaceTrailing = false
        lastKeyWasSpace = false
        applyAutoShiftIfNeeded(context: before)
        onStateChange?()
    }

    /// Forget the Latin word being composed if the host has emptied the field
    /// (a search field's clear button). Hosts don't always report that in a
    /// way that can be trusted at once, so it is also checked before each
    /// input and, by the keyboard, while idle.
    public func dropClearedComposition() {
        if latinWasCleared() { synchronize() }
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
        if let gesturePreview { return styledForShift(gesturePreview) }
        // Next words would be guesses about a word that is about to be typed.
        if gestureCorrection != nil, currentWord.isEmpty { return [] }
        // While a swipe is being corrected, what the user enters is what they
        // mean: nothing may replace it.
        guard currentWord == revertedWord || gestureCorrection != nil else { return computedSuggestions }
        // Nothing will be applied, so nothing may look about to be.
        return computedSuggestions.filter {
            // What was meant by one swipe is one word.
            gestureCorrection == nil || !$0.restoresMissedSpace
        }.map {
            Suggestion(text: $0.text, isLiteral: $0.isLiteral, isQuoted: $0.isQuoted,
                       restoresMissedSpace: $0.restoresMissedSpace)
        }
    }

    private var computedSuggestions: [Suggestion] {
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

    /// The words a swipe should be ranked against: the same window the
    /// typed-word ranking uses, with one difference. `precedingWords(of:)`
    /// treats the last word before the caret as the composition and skips
    /// it — right while typing, wrong after a swipe, whose word sits there
    /// with its space still owed and is exactly the context the next swipe
    /// needs. So when the swipe will *add* a word (the text under the caret
    /// is finished), the last word counts; when it will *replace* a typed
    /// composition, it does not.
    public var precedingWords: [String] {
        let text = proxy.textBeforeCursor ?? ""
        return Self.precedingWords(of: isTypingWord ? text : text + " ")
    }

    /// Whether the word before the caret is one being typed right now, start
    /// to end — the only thing a swipe may replace. A word merely under the
    /// caret (reopened by backspacing its space, or by a tap) is finished
    /// text, touched up or not, and a swipe after it adds the next word.
    private var isTypingWord: Bool {
        composedLetters > 0 && composedLetters >= currentWord.count
    }

    /// Whether text is selected. The first edit replaces it whole, so nothing
    /// may count characters back from the caret while it is there.
    private var hasSelection: Bool { proxy.selectedText?.isEmpty == false }

    /// Before an insertion that will replace a selection: whatever was being
    /// composed is not at the caret. Returns whether there was a selection.
    @discardableResult
    private func yieldToSelection() -> Bool {
        guard !composingLatin, hasSelection else { return false }
        endGestureAlternatives()
        lastAutocorrect = nil
        currentWord = ""
        composedLetters = 0
        pendingSpace = false
        autoSpaceTrailing = false
        return true
    }

    /// Store an asynchronously computed list; ignored if composition moved on.
    public func acceptComputedSuggestions(_ list: [Suggestion], for word: String) {
        guard word == currentWord, !showingGestureAlternatives else { return }
        cachedSuggestions = (word, list)
        // The live-Cyrillic composition shows the reading once it is known.
        if composingLatin, settings.latinLiveCyrillic {
            renderLatinComposition()
        }
    }

    /// Empty-composition starters follow the shift key (auto-shift at
    /// sentence starts capitalizes them, as the system keyboard does).
    private func styledForShift(_ list: [Suggestion]) -> [Suggestion] {
        guard currentWord.isEmpty,
              wholeWordShift(replacesSelection: hasSelection).isUppercased else { return list }
        // Rebuild the text but carry the flags across: dropping them cost the
        // gesture preview its middle-column pill at every sentence start, since
        // that is exactly when auto-shift is engaged.
        return list.map {
            Suggestion(text: $0.text.prefix(1).uppercased() + $0.text.dropFirst(),
                       isAutocorrect: $0.isAutocorrect,
                       isLiteral: $0.isLiteral,
                       isQuoted: $0.isQuoted,
                       restoresMissedSpace: $0.restoresMissedSpace)
        }
    }

    // MARK: - Key handling

    public func handle(_ action: Key.Action) {
        interruptVoice()
        dropClearedComposition()
        if action != .backspace {
            lastAutocorrect = nil // handleSpace re-sets it when it corrects
        }
        // Any key but backspace ends the gesture window: the bar returns to
        // ordinary suggestions and a later tap must not rewrite an old word.
        // Backspace is exempt because it *consumes* that state — see
        // handleBackspace, where it deletes the swiped word whole. Literal input
        // is exempt too, because resolveAutoSpace needs the state first.
        if action != .space { lastKeyWasSpace = false }
        gesturePreview = nil // a key by the other thumb ends the stroke's say
        switch action {
        case .input, .space, .return:
            releaseHeldWord()
            if yieldToSelection(), case .input = action {
                // Typing over part of a word goes on with that word.
                currentWord = Self.trailingWord(of: proxy.textBeforeCursor ?? "")
            }
        case .backspace, .shift, .switchLayer, .nextKeyboard, .emoji, .dictation:
            break // backspace may yet take the held word back
        }
        switch action {
        case .return:
            // A new line ends the sentence and everything owed with it.
            endGestureAlternatives()
            pendingSpace = false
            autoSpaceTrailing = false
        case .shift, .switchLayer, .nextKeyboard, .emoji, .dictation:
            // Navigation, not text. Reaching a digit means switching layers
            // first, and clearing the owed space there is why a digit after a
            // swipe arrived unspaced while a letter did not.
            break
        case .backspace, .input, .space:
            break // these settle the gesture/space state themselves, below
        }
        switch action {
        case .input(let text):
            resolveAutoSpace(before: text)
            insertLetter(text)
        case .space:
            // A space is already there from accepting a suggestion; don't add a
            // second one. An owed space is simply paid by this keypress.
            if autoSpaceTrailing {
                autoSpaceTrailing = false // the space is already written
                // Writing nothing still counts as a space PRESS, so the next one
                // completes the full stop. Without this an accepted suggestion
                // could never be ended with a double space.
                lastKeyWasSpace = true
                lastSpaceAt = now()
            } else {
                pendingSpace = false // owed, and this keypress pays it
                handleSpace()
            }
            // The space finished the word, so the swiped unit is no longer what
            // backspace removes — the space is. Left armed, backspace deleted as
            // many characters as the word was long, out of text that had grown
            // since: a swipe, a double-space full stop, then one backspace ate
            // back into the word. Cleared after handleSpace, which still needs
            // the gesture's alternatives to see that no autocorrect is pending.
            endGestureAlternatives()
        case .backspace:
            handleBackspace()
        case .return:
            if composingLatin {
                if let word = commitLatinComposition(trailing: "") {
                    finished(word, .typed)
                }
            } else if composedLetters > 0, !currentWord.isEmpty {
                if let replacement = pendingReplacement {
                    replaceCurrentWord(with: replacement, trailing: "", reportCommit: true)
                    // The line may already be sent: nothing to revert into.
                    lastAutocorrect = nil
                    releaseHeldWord()
                } else {
                    finished(currentWord, .typed)
                }
            }
            composedLetters = 0
            proxy.insertText("\n")
            currentWord = ""
            applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
        case .shift:
            toggleShift()
        case .switchLayer(let target):
            layer = target
        case .nextKeyboard, .emoji, .dictation:
            break // handled by the UI layer
        }
        onStateChange?()
    }

    /// Type an emoji picked from the emoji panel. It ends the word being
    /// composed like punctuation does, but takes an owed space the way a new
    /// word would ("сайн 😊", not "сайн😊"), and leaves shift alone.
    public func insertEmoji(_ emoji: String) {
        interruptVoice()
        dropClearedComposition()
        releaseHeldWord()
        gesturePreview = nil
        yieldToSelection()
        lastAutocorrect = nil
        lastKeyWasSpace = false
        if composingLatin {
            if let word = commitLatinComposition(trailing: "") {
                finished(word, .typed)
            }
        } else if composedLetters > 0, !currentWord.isEmpty {
            finished(currentWord, .typed, reportCommit: false)
        }
        endGestureAlternatives()
        if pendingSpace {
            pendingSpace = false
            proxy.insertText(" ")
        }
        autoSpaceTrailing = false // a written space stays: the emoji follows it
        proxy.insertText(emoji)
        currentWord = ""
        composedLetters = 0
        onStateChange?()
    }

    /// Speech is about to be typed at the caret. The word being composed is
    /// finished as it stands, and an owed space is left to the first word.
    public func beginVoice() {
        guard !isDictating else { return }
        dropClearedComposition()
        releaseHeldWord()
        gesturePreview = nil
        lastAutocorrect = nil
        if composingLatin {
            if let word = commitLatinComposition(trailing: "") { finished(word, .typed) }
        } else if composedLetters > 0, !currentWord.isEmpty {
            finished(currentWord, .typed, reportCommit: false)
        }
        // Read before the owed space is dropped: the text shows neither it nor,
        // in some hosts, the word just committed.
        let last = hasSelection ? nil : (proxy.textBeforeCursor ?? "").last
        voiceNeedsSpace = pendingSpace || last.map { !$0.isWhitespace && !"([{«„“\"".contains($0) } ?? false
        endGestureAlternatives()
        pendingSpace = false
        autoSpaceTrailing = false
        lastKeyWasSpace = false
        currentWord = ""
        composedLetters = 0
        voiceShown = ""
        isDictating = true
        onStateChange?()
    }

    /// Write the words now certain and show the ones still being recognised.
    public func typeVoice(_ update: VoiceTranscript.Update) {
        guard isDictating else { return }
        if !update.final.isEmpty {
            proxy.insertText(voiceSpaced(update.final)) // replaces what was shown
            voiceShown = ""
            voiceNeedsSpace = true
        }
        let shown = update.partial.isEmpty ? "" : voiceSpaced(update.partial)
        // Fields that ignore marked text get finished words only.
        if shown != voiceShown, settings.latinMarkedText {
            proxy.setMarkedText(shown)
            voiceShown = shown
        }
    }

    /// The recogniser has said everything it will: back to ordinary typing.
    public func endVoice() {
        guard isDictating else { return }
        if !voiceShown.isEmpty { proxy.unmarkText() }
        voiceShown = ""
        isDictating = false
        synchronize()
    }

    private func interruptVoice() {
        guard isDictating else { return }
        endVoice()
        onVoiceInterrupted?()
    }

    private func voiceSpaced(_ text: String) -> String {
        guard voiceNeedsSpace, let first = text.first, !first.isWhitespace,
              !Self.wordBreakers.contains(first) else { return text }
        return " " + text
    }

    /// Swap letter layers. A word being composed in Latin commits first — it
    /// cannot be continued in Cyrillic — and the suggestion cache is dropped
    /// because the engine is about to change with the mode.
    public func setInputMode(_ mode: InputMode) {
        guard mode != settings.inputMode else { return }
        interruptVoice()
        dropClearedComposition()
        commitLatinComposition(trailing: "")
        settings.inputMode = mode
        cachedSuggestions = nil
        onStateChange?()
    }

    /// Double-tap on shift engages caps lock (UI detects the double tap).
    public func engageCapsLock() {
        shiftState = .capsLock
        onStateChange?()
    }

    /// Space-bar cursor mode: move the insertion point and re-derive state.
    public func moveCursor(by offset: Int) {
        interruptVoice()
        lastAutocorrect = nil
        // Leaving the word finishes it: a provisional word cannot be moved
        // away from.
        commitLatinComposition(trailing: "")
        proxy.adjustPosition(by: offset)
        synchronize()
    }

    /// Suggestion-bar tap: replace the current word and append a space,
    /// exactly like tapping a candidate on the system keyboard. Tapping the
    /// literal additionally learns the typed word.
    public func applySuggestion(_ suggestion: Suggestion) {
        interruptVoice()
        dropClearedComposition()
        gesturePreview = nil
        let replacesSelection = yieldToSelection()
        // Correcting a swipe: the word is already committed with its space, so
        // remove it wholesale rather than deleting the (empty) composition.
        if showingGestureAlternatives, committedGesture != nil {
            for _ in 0..<committedGestureLength { proxy.deleteBackward() }
            let separator = Self.needsLeadingSpace(before: proxy.textBeforeCursor ?? "") ? " " : ""
            // Accepting a suggestion COMPLETES the word, so unlike a raw swipe
            // it gets a real trailing space — which is what lets the next
            // suggestion tap add a second word instead of replacing this one.
            proxy.insertText(separator + suggestion.text + " ")
            endGestureAlternatives()
            // What they meant, in place of what the swipe was read as.
            heldWords = []
            finished(suggestion.text, .suggestion, reportCommit: false)
            currentWord = ""
            composedLetters = 0
            pendingSpace = false
            autoSpaceTrailing = true
            onGestureReplaced?(suggestion.text)
            onStateChange?()
            return
        }
        releaseHeldWord()
        lastAutocorrect = nil
        // A correction learns its word itself, in `finished`.
        // Quoted means space would have replaced it, dictionary word or not
        // (a rare name), so keeping it must hold next time too. In Latin mode
        // it only means Cyrillic was the better guess for an English word.
        if suggestion.isLiteral, suggestion.text.count >= 2, gestureCorrection == nil,
           suggestion.isQuoted && !isLatinMode || !engine.contains(suggestion.text) {
            // In Latin mode this keeps a Latin word Latin from now on.
            onLearnWord?(suggestion.text)
        }
        if composingLatin {
            commitLatinComposition(with: suggestion.text, trailing: " ")
        } else {
            for _ in 0..<currentWord.count { proxy.deleteBackward() }
            // A next-word prediction tapped right after a mark ("сайн,") needs
            // the space no key has written.
            let separator = currentWord.isEmpty && !replacesSelection
                && Self.needsLeadingSpace(before: proxy.textBeforeCursor ?? "") ? " " : ""
            proxy.insertText(separator + suggestion.text + " ")
        }
        // A fresh word replaced whatever was here, so an older gesture is no
        // longer the thing backspace should remove.
        endGestureAlternatives()
        pendingSpace = false
        autoSpaceTrailing = true
        currentWord = ""
        composedLetters = 0
        applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
        finished(suggestion.text, .suggestion, restoredSpace: suggestion.restoresMissedSpace)
        if suggestion.restoresMissedSpace { onMissedSpace?(true) }
        onStateChange?()
    }

    /// Commit a swiped word: replace whatever is composed, insert the word plus
    /// its own space (a gesture is a whole word, so the space comes free — one
    /// of gesture typing's real wins), and hand the runners-up to the bar so a
    /// wrong first guess is one tap from fixed.
    ///
    /// Capitalisation follows the same auto-shift state as typing, so a gesture
    /// at the start of a sentence is capitalised like a typed word.
    public func applyGesture(_ candidates: [GestureCandidate]) {
        interruptVoice()
        guard let best = candidates.first else { return }
        gesturePreview = nil
        releaseHeldWord()
        let replacesSelection = yieldToSelection()
        // What this swipe was ranked against, kept so the next swipe can
        // reconsider it (see `revisableGesture`).
        let rankedAgainst = precedingWords
        let shift = wholeWordShift(replacesSelection: replacesSelection)
        let cased = Self.cased(best.word, for: shift)
        // Only a word being typed is a composition to overwrite. A word the
        // last gesture committed, or one the caret merely rests on, is
        // finished text even though `currentWord` stays on it so that typing
        // can extend it: a swipe there adds the next word.
        if isTypingWord {
            for _ in 0..<currentWord.count { proxy.deleteBackward() }
        }
        endGestureAlternatives()
        composedLetters = 0
        // Space goes IN FRONT, not behind — the system keyboard's convention.
        // A trailing space would have to be deleted again before a comma or a
        // full stop, and it makes backspace ambiguous (is it removing the space
        // or the word?). Leading it means the text always ends on the word.
        let separator = !replacesSelection
            && Self.needsLeadingSpace(before: proxy.textBeforeCursor ?? "") ? " " : ""
        let inserted = separator + cased
        proxy.insertText(inserted)
        // Composition stays on the word, so typing on extends it and the
        // suggestion cache keys correctly.
        currentWord = cased
        lastAutocorrect = nil
        // A swipe is not a key press, so `handle` never cleared this. Left
        // set, swipe–space–swipe–space read as two consecutive space presses
        // and every second word got a full stop.
        lastKeyWasSpace = false
        committedGesture = cased
        committedGestureLength = inserted.count
        committedGestureRanking = (best.word.lowercased(), candidates, rankedAgainst)
        // No pill on any of these: the word is already written, so a capsule
        // would read as a pending action waiting to be confirmed. The pill
        // belongs to the live preview, where it does mean "this is what you get".
        // Three alternatives: the bar has three columns, and the decoder may
        // hand over a deeper list so the context rerank has room to work.
        cachedSuggestions = (cased, candidates.dropFirst().prefix(3).map {
            Suggestion(text: Self.cased($0.word, for: shift))
        })
        showingGestureAlternatives = true
        // The space is owed, not written: what comes next decides whether it
        // appears at all (see resolveAutoSpace).
        pendingSpace = true
        autoSpaceTrailing = false
        if shiftState == .shifted { shiftState = .lowercase }
        finished(cased, .gesture, held: true)
        onStateChange?()
    }

    /// The shift a whole word (a swipe or a tapped prediction) is written
    /// with. Straight after "." there is no space yet, so the shift key stays
    /// lowercase for the letters of an address; but a whole word brings that
    /// space itself, and with it starts the sentence.
    private func wholeWordShift(replacesSelection: Bool) -> ShiftState {
        guard settings.autoCapitalize, shiftState == .lowercase, !replacesSelection else { return shiftState }
        let before = proxy.textBeforeCursor ?? ""
        return Self.needsLeadingSpace(before: before) && Self.wantsAutoShift(context: before + " ")
            ? .shifted : .lowercase
    }

    /// `word` as the shift key would have typed it.
    private static func cased(_ word: String, for shift: ShiftState) -> String {
        switch shift {
        case .lowercase: word
        case .shifted: word.prefix(1).uppercased() + word.dropFirst()
        case .capsLock: word.uppercased()
        }
    }

    /// Whether a word inserted here needs a space in front: yes unless we are
    /// at the very start, already after whitespace, or after an opening
    /// delimiter that hugs the word it introduces.
    static func needsLeadingSpace(before text: String) -> Bool {
        guard let last = text.last else { return false }
        if last.isWhitespace || last.isNewline { return false }
        return !"([{«“'\"-–—/".contains(last)
    }

    /// Show what the stroke resolves to *while the finger is still moving*,
    /// without touching the text. The best guess sits in the middle column so
    /// the eye has one fixed place to watch.
    public func previewGesture(_ candidates: [GestureCandidate]) {
        guard let best = candidates.first else { return }
        let rest = candidates.dropFirst().map { Suggestion(text: $0.word) }
        var slots: [Suggestion] = []
        slots.append(rest.first ?? Suggestion(text: "")) // spacer keeps it centred
        slots.append(Suggestion(text: best.word, isAutocorrect: true))
        if rest.count > 1 { slots.append(rest[1]) }
        // Kept apart from the real suggestions: a preview is only ever looked
        // at. Stored among them it could be applied by a space from the other
        // thumb, and dropping it lost the last swipe's alternatives.
        gesturePreview = slots
        // Deliberately no onStateChange: that re-renders the whole key grid,
        // and this fires ~25 times a second with the finger still moving. The
        // caller pushes `suggestions` straight to the bar instead.
    }

    /// Drop a live preview when its gesture is abandoned.
    public func clearGesturePreview() {
        guard gesturePreview != nil else { return }
        gesturePreview = nil
        onStateChange?()
    }

    /// The live preview's bar slots, while a swipe is under way.
    private var gesturePreview: [Suggestion]?

    private func endGestureAlternatives() {
        showingGestureAlternatives = false
        committedGesture = nil
        committedGestureLength = 0
        committedGestureRanking = nil
        cachedSuggestions = nil
    }

    /// The previous swipe, while it is still exactly as it was written — no
    /// key, bar tap, backspace or caret move since — so the next swipe may
    /// rewrite it (post-correction, `GestureContext.revise`). Nil otherwise.
    public var revisableGesture: RevisableGesture? {
        guard committedGesture != nil, showingGestureAlternatives,
              let ranking = committedGestureRanking else { return nil }
        return RevisableGesture(word: ranking.word, candidates: ranking.candidates,
                                context: ranking.context)
    }

    public struct RevisableGesture: Equatable, Sendable {
        /// The word the swipe wrote, lowercase.
        public let word: String
        /// Its candidates as ranked when it was written.
        public let candidates: [GestureCandidate]
        /// The words it was ranked against, oldest first.
        public let context: [String]
    }

    /// Rewrite the previous swipe as `word`, keeping its capitalisation and
    /// its leading space. Called just before the next swipe is applied, when
    /// that swipe has made a different reading of the previous one likelier.
    public func reviseGesture(to word: String) {
        guard let old = committedGesture, revisableGesture != nil,
              word.lowercased() != old.lowercased() else { return }
        let allCaps = old.count > 1 && old == old.uppercased()
        let cased = allCaps ? word.uppercased()
            : old.first?.isUppercase == true ? word.prefix(1).uppercased() + word.dropFirst()
            : word.lowercased()
        let separator = String(repeating: " ", count: max(committedGestureLength - old.count, 0))
        for _ in 0..<committedGestureLength { proxy.deleteBackward() }
        proxy.insertText(separator + cased)
        committedGesture = cased
        committedGestureLength = separator.count + cased.count
        currentWord = cased
        if let ranking = committedGestureRanking {
            committedGestureRanking = (word.lowercased(), ranking.candidates, ranking.context)
        }
        if !heldWords.isEmpty { heldWords[heldWords.count - 1].word = cased }
        onGestureRevised?(old, cased)
    }

    // MARK: - Correcting a swipe

    /// A swiped word taken back out, waiting for the word it should have been.
    private struct GestureCorrection {
        /// What the swipe wrote, as cased.
        let word: String
        /// Exactly what was removed, leading space included.
        let removed: String
        /// The text it was removed from.
        let before: String

        /// Hosts cut long contexts at the front, so compare what both have.
        func isInPlace(_ text: String) -> Bool {
            text.hasPrefix(before) || (before.count > 24 && text.contains(before.suffix(24)))
        }
    }
    private var gestureCorrection: GestureCorrection?

    /// Whether the last thing written is a swiped word that can still be
    /// corrected.
    public var canCorrectGesture: Bool { committedGesture != nil && showingGestureAlternatives }
    /// The swiped word being corrected, until the right one is entered.
    public var correctingGesture: String? { gestureCorrection?.word }

    /// The swipe was read wrong and the right word is not in the bar: take the
    /// word out and wait. The next word entered, typed or picked from the
    /// bar, is what the swipe meant (`onGestureCorrected`).
    public func beginCorrectingGesture() {
        guard canCorrectGesture, let word = committedGesture else { return }
        let length = committedGestureLength
        let hadSpace = length > word.count
        gesturePreview = nil
        heldWords = []
        lastAutocorrect = nil
        endGestureAlternatives()
        for _ in 0..<length { proxy.deleteBackward() }
        currentWord = ""
        composedLetters = 0
        autoSpaceTrailing = false
        pendingSpace = hadSpace // the next word needs the space this one had
        if shiftState == .lowercase, word.first?.isUppercase == true { shiftState = .shifted }
        gestureCorrection = GestureCorrection(
            word: word, removed: (hadSpace ? " " : "") + word, before: proxy.textBeforeCursor ?? ""
        )
        onStateChange?()
    }

    /// Never mind. The swiped word comes back if nothing was typed in its
    /// place.
    public func cancelCorrectingGesture() {
        guard let correction = gestureCorrection else { return }
        gestureCorrection = nil
        if composedLetters == 0, currentWord.isEmpty, proxy.textBeforeCursor ?? "" == correction.before {
            proxy.insertText(correction.removed)
            currentWord = correction.word
            pendingSpace = true
            if shiftState == .shifted { shiftState = .lowercase }
        }
        onStateChange?()
    }

    /// The user removed `word` from the suggestions: it must not return by way
    /// of the last swipe's shortlist either.
    public func forgetGestureCandidate(_ word: String) {
        guard let ranking = committedGestureRanking else { return }
        committedGestureRanking = (
            ranking.word,
            ranking.candidates.filter { $0.word.lowercased() != word.lowercased() },
            ranking.context
        )
    }

    /// The keyboard is going away: nothing held can be taken back any more,
    /// and the system keeps whatever Latin was being composed as typed.
    public func settle() {
        interruptVoice()
        releaseHeldWord()
        gestureCorrection = nil
        gesturePreview = nil
        if composingLatin, settings.latinMarkedText { proxy.unmarkText() }
        latinDisplayed = nil
    }

    /// The word the last gesture committed, so tapping an alternative replaces
    /// it instead of appending after it.
    private var committedGesture: String?
    /// Characters the gesture inserted, word plus any leading space, so undoing
    /// it restores exactly the previous text.
    private var committedGestureLength = 0
    /// The committed swipe's word, candidates and context, for post-correction.
    private var committedGestureRanking: (word: String, candidates: [GestureCandidate], context: [String])?
    /// A space is OWED but not yet written. Set when a gesture commits a word:
    /// the text ends on the word, and what comes next decides. A letter or digit
    /// gets the space; a comma, full stop or quote attaches directly. This is
    /// what the system keyboard does, and it is why punctuation after a swipe
    /// needs no cleanup.
    private var pendingSpace = false

    /// A space we inserted IS in the text — after accepting a suggestion, which
    /// completes the word outright. Punctuation typed next removes it again, so
    /// "байх " + "," reads "байх,".
    private var autoSpaceTrailing = false

    /// Whether the previous key was the space bar. The double-space-period rule
    /// needs two space *presses*, which the text alone cannot tell us.
    private var lastKeyWasSpace = false
    /// When that space was pressed. The rule is a *double tap*, not "two
    /// spaces eventually": a space, a pause to think, and another space is
    /// two words' worth of spacing, not a sentence end.
    private var lastSpaceAt: TimeInterval = -.infinity
    /// Longest gap between the two presses that still reads as a double tap:
    /// the system double-tap interval, not a looser value.
    public static let doubleSpaceWindow: TimeInterval = 0.25
    /// Monotonic clock, injectable so tests can pause between presses.
    public var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    /// Where a double-space full stop can land, as the number of characters to
    /// remove before writing ". ", or nil if this is not the end of a sentence.
    ///
    /// The second press arrives in one of two states. On the letter itself,
    /// when the space it pays for was only owed and never written — the full
    /// stop simply appends. Or on that letter's single trailing space, which
    /// the full stop replaces. A second space, an existing full stop or an
    /// empty field is neither, and a plain space is written instead.
    static func fullStopReplacement(in text: String) -> Int? {
        guard let last = text.last else { return nil }
        if last.isLetter || last.isNumber { return 0 }
        guard last == " ", let anchor = text.dropLast().last,
              anchor.isLetter || anchor.isNumber else { return nil }
        return 1
    }

    /// Whether `text` should have a space in front of it when one is owed.
    /// Letters and digits start a new word; punctuation belongs to the last one.
    static func wantsSpaceBefore(_ text: String) -> Bool {
        guard let character = text.first else { return false }
        return character.isLetter || character.isNumber
    }

    /// Settle a deferred or already-written space against the character about to
    /// be inserted. Called for every literal input.
    private func resolveAutoSpace(before text: String) {
        let wantsSpace = Self.wantsSpaceBefore(text)
        if pendingSpace {
            pendingSpace = false
            if wantsSpace { proxy.insertText(" ") }
            // Either way the committed word is finished: what follows is either
            // a new word or punctuation hanging off the old one.
            currentWord = ""
            composedLetters = 0
            endGestureAlternatives()
        } else if autoSpaceTrailing {
            autoSpaceTrailing = false
            if !wantsSpace { proxy.deleteBackward() }
        }
    }
    /// While set, the bar is showing gesture runners-up and the async engine
    /// result for the empty composition must not overwrite them.
    private var showingGestureAlternatives = false

    // MARK: - Behaviors

    private func insertLetter(_ text: String) {
        if isLatinMode {
            insertLatinLetter(text)
            return
        }
        // Punctuation or a digit after a composed word finishes it. Reported
        // before the mark is written, so a full stop doesn't hide the word
        // before it.
        if !MongolianLayout.alphabet.contains(text.lowercased()),
           composedLetters > 0, !currentWord.isEmpty {
            // Punctuation applies the pending correction just as space does.
            if text.count == 1, let mark = text.first, Self.correctingMarks.contains(mark),
               let replacement = pendingReplacement {
                replaceCurrentWord(with: replacement, trailing: text, reportCommit: false)
                if shiftState == .shifted { shiftState = .lowercase }
                return
            }
            finished(currentWord, .typed, reportCommit: false)
        }
        let output = shiftState.isUppercased ? text.uppercased() : text
        proxy.insertText(output)

        if MongolianLayout.alphabet.contains(text.lowercased()) {
            currentWord += output
            composedLetters += 1
        } else {
            currentWord = "" // punctuation and digits break composition
            composedLetters = 0
        }
        if shiftState == .shifted {
            shiftState = .lowercase
        }
    }

    private func handleSpace() {
        // The word this space finishes, if the user composed it here. Read
        // before the paths below reset the composition.
        let composed = composedLetters > 0 && !currentWord.isEmpty
        defer { composedLetters = 0 }
        if composingLatin {
            let typed = currentWord
            let expansion = shortcuts[typed.lowercased()]
            guard let word = commitLatinComposition(with: expansion, trailing: " ") else { return }
            if word != typed { lastAutocorrect = (typed, word, " ", restoredSpace: false) }
            lastKeyWasSpace = true
            lastSpaceAt = now()
            applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
            if composed { finished(word, .typed) }
            return
        }
        if let replacement = pendingReplacement {
            replaceCurrentWord(with: replacement, trailing: " ", reportCommit: true)
            lastKeyWasSpace = true
            lastSpaceAt = now()
            applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
            return
        }
        if composed { finished(currentWord, .typed) }
        // Two space PRESSES make a full stop — not "the text happens to end with
        // a space". Testing the text alone meant a single press turned into a
        // period whenever a space was already there for some other reason:
        // after deleting a selected word, or after tapping the caret past one.
        let pressedAt = now()
        if settings.doubleSpacePeriod,
           lastKeyWasSpace,
           pressedAt - lastSpaceAt <= Self.doubleSpaceWindow,
           let drop = Self.fullStopReplacement(in: proxy.textBeforeCursor ?? "") {
            for _ in 0..<drop { proxy.deleteBackward() }
            proxy.insertText(". ")
            lastKeyWasSpace = false // a third press must not cascade
        } else {
            proxy.insertText(" ")
            lastKeyWasSpace = true
            lastSpaceAt = pressedAt
        }
        currentWord = ""
        applyAutoShiftIfNeeded(context: proxy.textBeforeCursor ?? "")
    }

    private struct Replacement {
        let text: String
        /// A text shortcut's expansion, which is no word of its own.
        let isShortcut: Bool
        /// The typed word's two halves with the space between them.
        var restoresMissedSpace = false
    }

    /// What ending the current word now would put in its place. Shortcuts
    /// expand first and win over autocorrect (system behavior).
    private var pendingReplacement: Replacement? {
        guard !currentWord.isEmpty, currentWord != revertedWord, gestureCorrection == nil else { return nil }
        if let expansion = shortcuts[currentWord.lowercased()] {
            return Replacement(text: expansion, isShortcut: true)
        }
        guard settings.autocorrect,
              let correction = suggestions.first(where: \.isAutocorrect),
              correction.text != currentWord else { return nil }
        return Replacement(
            text: correction.text, isShortcut: false, restoresMissedSpace: correction.restoresMissedSpace
        )
    }

    /// Swap the word before the caret for its replacement, then write the key
    /// that ended it. Reported before that key, so that a full stop doesn't
    /// hide the word before this one.
    private func replaceCurrentWord(with replacement: Replacement, trailing: String, reportCommit: Bool) {
        let typed = currentWord
        let composed = composedLetters > 0
        for _ in 0..<typed.count { proxy.deleteBackward() }
        proxy.insertText(replacement.text)
        if composed, !replacement.isShortcut {
            finished(replacement.text, .typed, reportCommit: reportCommit, held: true,
                     restoredSpace: replacement.restoresMissedSpace)
        }
        if !trailing.isEmpty { proxy.insertText(trailing) }
        lastAutocorrect = (typed, replacement.text, trailing, restoredSpace: replacement.restoresMissedSpace)
        if replacement.restoresMissedSpace { onMissedSpace?(true) }
        currentWord = ""
        composedLetters = 0
    }

    /// Whether the last correction is still right before the caret. The host
    /// may have moved the caret or cleared the field since, and reverting
    /// there would delete someone else's text.
    private func isAtCaret(
        _ revert: (typed: String, corrected: String, trailing: String, restoredSpace: Bool)
    ) -> Bool {
        let written = revert.corrected + revert.trailing
        // Some fields report only the current line.
        let line = written.split(separator: "\n", omittingEmptySubsequences: false).last.map(String.init)
        return (proxy.textBeforeCursor ?? "").hasSuffix(line ?? written)
    }

    private func handleBackspace() {
        // Deleting invalidates any space owed or auto-written.
        defer { pendingSpace = false; autoSpaceTrailing = false }

        // A selection is deleted whole by ONE call. Every multi-character path
        // below would keep deleting past it and eat the surrounding words, which
        // is exactly what happened when a double-tapped word was backspaced
        // while a swiped word was still queued for whole-word deletion.
        if hasSelection {
            releaseHeldWord()
            endGestureAlternatives()
            lastAutocorrect = nil
            proxy.deleteBackward()
            currentWord = Self.trailingWord(of: proxy.textBeforeCursor ?? "")
            composedLetters = 0
            return
        }
        // A swiped word was entered as one unit, so it deletes as one unit:
        // backspace after a gesture removes the whole word and its space
        // rather than nibbling a letter off the end.
        if let deleted = committedGesture {
            let length = committedGestureLength
            heldWords = []
            endGestureAlternatives()
            for _ in 0..<length { proxy.deleteBackward() }
            currentWord = Self.trailingWord(of: proxy.textBeforeCursor ?? "")
            composedLetters = 0
            onGestureDeleted?(deleted)
            return
        }
        // Backspace immediately after an autocorrect reverts to the typed
        // word (removes "corrected " and restores the original).
        if let revert = lastAutocorrect, isAtCaret(revert) {
            lastAutocorrect = nil
            heldWords = []
            for _ in 0..<(revert.corrected.count + revert.trailing.count) { proxy.deleteBackward() }
            currentWord = revert.typed
            composedLetters = revert.typed.count
            if revert.restoredSpace { onMissedSpace?(false) }
            if isLatinMode {
                // Back to composing the Latin letters, shown as typed.
                renderLatinComposition(showing: revert.typed)
            } else {
                proxy.insertText(revert.typed)
                revertedWord = revert.typed
            }
            return
        }
        lastAutocorrect = nil
        releaseHeldWord()
        if composingLatin {
            if !currentWord.isEmpty { currentWord.removeLast() }
            composedLetters = max(0, composedLetters - 1)
            if currentWord.isEmpty {
                clearLatinComposition()
            } else {
                renderLatinComposition()
            }
            return
        }
        proxy.deleteBackward()
        if !currentWord.isEmpty {
            currentWord.removeLast()
            composedLetters = max(0, composedLetters - 1)
        } else {
            currentWord = Self.trailingWord(of: proxy.textBeforeCursor ?? "")
            composedLetters = 0
        }
    }

    // MARK: - Latin (transliterated) composition

    /// Latin mode: letters extend a provisional composition instead of being
    /// written; anything else finishes it first.
    private func insertLatinLetter(_ text: String) {
        let output = shiftState.isUppercased ? text.uppercased() : text
        let lower = text.lowercased()
        if LatinLayout.alphabet.contains(lower)
            || (composingLatin && LatinLayout.compositionMarks.contains(lower)) {
            if !composingLatin {
                // Whatever word the caret sat on is finished text — a Latin
                // composition cannot extend a Cyrillic word.
                currentWord = ""
                composedLetters = 0
            }
            currentWord += output
            composedLetters += 1
            renderLatinComposition()
        } else {
            // Punctuation and digits finish the word (its Cyrillic reading
            // commits) and follow it directly.
            if let word = commitLatinComposition(trailing: "") {
                finished(word, .typed, reportCommit: false)
            }
            proxy.insertText(output)
            currentWord = ""
            composedLetters = 0
        }
        if shiftState == .shifted {
            shiftState = .lowercase
        }
    }

    /// Show the composition: the Latin as typed, or (live-Cyrillic setting)
    /// the reading space would commit. Marked text when the setting allows,
    /// else written letters replaced wholesale.
    private func renderLatinComposition(showing forced: String? = nil) {
        var display = forced ?? currentWord
        // Only an already-computed reading: the engine runs off the main
        // thread and a long unknown word can take it a few hundred ms.
        // `acceptComputedSuggestions` re-renders when the answer lands.
        if forced == nil, settings.latinLiveCyrillic,
           let cached = cachedSuggestions, cached.word == currentWord,
           let pill = cached.list.first(where: \.isAutocorrect) {
            display = pill.text
        }
        if latinDisplayed == nil {
            latinAnchor = proxy.textBeforeCursor ?? ""
            latinSeenInField = false
        }
        latinPreviouslyDisplayed = latinDisplayed ?? ""
        if settings.latinMarkedText {
            takeBackCommittedLatin()
            proxy.setMarkedText(display)
        } else {
            for _ in 0..<(latinDisplayed?.count ?? 0) { proxy.deleteBackward() }
            proxy.insertText(display)
        }
        latinDisplayed = display
        latinDrawnAt = now()
    }

    /// A host that writes its text back while a word is being composed (SwiftUI
    /// can, on the first letter) turns the marked letters into ordinary ones.
    /// Marked text drawn next would land beside them: "BBai". They show in the
    /// text before the caret then, which marked text doesn't. Where a host
    /// counts marked text too, this deletes inside it, to the same effect.
    private func takeBackCommittedLatin() {
        guard let displayed = latinDisplayed, !displayed.isEmpty, !hasSelection,
              proxy.textBeforeCursor == latinAnchor + displayed else { return }
        for _ in 0..<displayed.count { proxy.deleteBackward() }
    }

    /// Whether the host has emptied the field under the composition. The text
    /// before the caret cannot tell: it leaves marked text out, so it reads
    /// the same with the word there and with the word gone. `hasText` counts
    /// it. A field that never said it holds text is not believed when it says
    /// it holds none.
    private func latinWasCleared() -> Bool {
        guard latinDisplayed?.isEmpty == false, now() - latinDrawnAt >= Self.staleReportWindow else { return false }
        if proxy.hasText { latinSeenInField = true }
        return latinSeenInField && !proxy.hasText
    }

    /// Whether the text before the caret still reads as it did when the
    /// composition was last drawn. A host may or may not count marked text as
    /// part of the document, and may answer for the key before; anything else
    /// means the caret or the text has moved.
    private var latinCompositionIsInPlace: Bool {
        guard let displayed = latinDisplayed, let text = proxy.textBeforeCursor else { return true }
        // Enough to tell places apart; hosts cut long contexts at the front.
        let anchor = latinAnchor.suffix(24)
        var tails = [displayed, latinPreviouslyDisplayed]
        if settings.latinMarkedText { tails.append("") }
        return tails.contains { tail in
            anchor.count < 24 ? text == anchor + tail : text.hasSuffix(anchor + tail)
        }
    }

    /// Take the composition off screen without committing anything.
    private func clearLatinComposition() {
        guard let displayed = latinDisplayed else { return }
        if settings.latinMarkedText {
            takeBackCommittedLatin()
            proxy.setMarkedText("")
            proxy.unmarkText()
        } else {
            for _ in 0..<displayed.count { proxy.deleteBackward() }
        }
        latinDisplayed = nil
    }

    /// Finish the Latin composition: `chosen`, else the bar's pill — the
    /// Cyrillic reading, or the Latin itself when it reads as English —
    /// replaces the provisional text, followed by `trailing`. Returns the
    /// committed word; nil when nothing was composing.
    @discardableResult
    private func commitLatinComposition(with chosen: String? = nil, trailing: String) -> String? {
        guard let displayed = latinDisplayed else { return nil }
        let word = chosen
            ?? suggestions.first(where: \.isAutocorrect)?.text
            ?? currentWord
        if settings.latinMarkedText {
            takeBackCommittedLatin()
            proxy.insertText(word + trailing) // final text replaces the marked text
        } else {
            for _ in 0..<displayed.count { proxy.deleteBackward() }
            proxy.insertText(word + trailing)
        }
        latinDisplayed = nil
        currentWord = ""
        composedLetters = 0
        cachedSuggestions = nil
        return word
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

    static func trailingWord(of context: String) -> String {
        var word = ""
        for ch in context.reversed() {
            if wordBreakers.contains(ch) { break }
            word.append(ch)
        }
        return String(word.reversed())
    }

    /// A composed word is finished: tell the observers. `reportCommit: false`
    /// keeps a punctuation-ended word out of `onWordCommitted`, whose swipe
    /// recorder semantics predate it. `held` reports `onWordFinished` only
    /// once the word can no longer be taken back. `restoredSpace`: `word` is
    /// two words, finished with one key and reported one by one.
    private func finished(_ word: String, _ source: WordCommitSource, reportCommit: Bool = true,
                          held: Bool = false, restoredSpace: Bool = false) {
        if let correction = gestureCorrection {
            gestureCorrection = nil
            // A new swipe is a new guess, not an answer.
            if source != .gesture, word.lowercased() != correction.word.lowercased() {
                if word.count >= 2, !engine.contains(word) { onLearnWord?(word) }
                onGestureCorrected?(correction.word, word)
            }
        }
        let words = restoredSpace ? word.split(separator: " ").map(String.init) : [word]
        if reportCommit { words.forEach { onWordCommitted?($0, source) } }
        guard onWordFinished != nil, mayLearn() else { return }
        var text = proxy.textBeforeCursor ?? ""
        heldWords = []
        for word in words.reversed() {
            heldWords.insert((word, Self.previousWord(before: word, in: text)), at: 0)
            if let range = text.range(of: word, options: .backwards) {
                text = String(text[..<range.lowerBound])
            }
        }
        if !held { releaseHeldWord() }
    }

    private func releaseHeldWord() {
        let held = heldWords
        heldWords = []
        for entry in held { onWordFinished?(entry.word, entry.previous) }
    }

    /// The word before `word` in the same sentence, read from the document.
    /// Commit points report either just after the word is written followed
    /// by a space (the text ends with a breaker: the word is the last token)
    /// or with the caret still touching it (precedingWords skips the word
    /// under the caret, so its last token is the one before).
    static func previousWord(before word: String, in text: String) -> String? {
        let tokens = precedingWords(of: text)
        guard let lastCharacter = text.last, wordBreakers.contains(lastCharacter) else {
            return tokens.last
        }
        guard tokens.last == word.lowercased(), tokens.count >= 2 else { return nil }
        return tokens[tokens.count - 2]
    }

    /// The words preceding the current composition within the same sentence
    /// (oldest first, at most two) — the context-ranking trigram's window.
    /// Sentence-ending punctuation or a newline resets it; the proxy's
    /// truncated context therefore degrades gracefully to sentence start.
    public static func precedingWords(of context: String) -> [String] {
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
