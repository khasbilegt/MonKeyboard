import UIKit
import MonKeyboardKit

/// Principal class of the keyboard extension. Thin glue: all input behavior
/// lives in `InputController` (testable), all rendering in `KeyboardView`.
final class KeyboardViewController: UIInputViewController {

    private var keyboardView: KeyboardView!
    private var input: InputController!
    /// Suggestion queries run off the main thread (a dictionary-miss scan is
    /// the priciest thing the keyboard does); stale results are dropped.
    private let suggestionScheduler = SuggestionScheduler()
    private var heightConstraint: NSLayoutConstraint?
    /// Built on first use: most sessions never open emoji.
    private var emojiPanel: EmojiPanelView?
    private var showingEmoji = false
    /// Emoji search: the keys type into the panel's field, not the host.
    private var emojiSearchInput: EmojiSearchInput?
    /// Built on first search; dropped when the user's keywords or Latin
    /// table change (reloadSharedData), so edits in Settings apply.
    private var emojiSearchCache: EmojiSearch?
    private var emojiUserKeywords = EmojiUserKeywords()
    private var emojiSearch: EmojiSearch {
        if let cached = emojiSearchCache { return cached }
        let search = EmojiSearch.bundled(catalog: Self.emojiCatalog, latin: latinMap, user: emojiUserKeywords)
        emojiSearchCache = search
        return search
    }
    /// The keys' top edge: 0, or under the search field in emoji search.
    private var keyboardTop: NSLayoutConstraint?
    /// Only what this OS can draw; computed once, on first open.
    private static let emojiCatalog = EmojiCatalog.bundled.drawable()
    private var themeTracker = ThemeTracker()
    /// Tracks the system's dynamic keyboard-appearance flips (see viewDidAppear).
    private var appearancePoll: Timer?

    override func loadView() {
        // .keyboard renders the system material that matches the iOS 26
        // container lip above us, so the resting body has no top seam (a plain
        // .default view seams against the lip).
        let host = DiagnosticInputView(frame: .zero, inputViewStyle: .keyboard)
        host.allowsSelfSizing = true
        host.onDebug = { [weak self] line in self?.appendDebug(line) }
        view = host
    }

    // MARK: - Touch diagnostics (Оношилгоо toggle in the app)

    private let debugLabel = UILabel()
    private var debugLines: [String] = []
    /// Mirrors of the shared store, kept for the debug overlay and for
    /// rebuilding the engine. Refreshed in `reloadSharedData`.
    private var excludedWords: Set<String> = []
    private var userWordSet: Set<String> = []
    /// Personal words as the engine takes them, kept so a mode switch can
    /// rebuild the engine without re-reading the store.
    private var userLexicon: MemoryLexicon?

    // MARK: On-device learning (PersonalModel)

    /// What this person's typing taught; nil when learning is off or the
    /// shared store is unreachable (no Full Access).
    private var personal: PersonalModel?
    /// Their most used words, searched unpruned by the engine.
    private var habitual: MemoryLexicon?
    /// Finished words not yet written to the store; flushed in batches and
    /// whenever the keyboard goes away.
    private var pendingUsage: [(word: String, previous: String?)] = []
    private static let usageFlushBatch = 20
    /// How much of the learned data is held in memory.
    private static let personalWordLimit = 3_000
    private static let personalPairLimit = 10_000
    private static let habitualLimit = 2_000
    /// Learned unknown words join the personal words at this frequency.
    private static let promotedWordFrequency = 20_000
    /// Only touched when the overlay is on, so the mmap stays unopened for
    /// everyone else.
    private lazy var debugLexicon: any Lexicon = Dictionaries.bundled()
    /// Swipes to words. The decoder inside is built on the first swipe; its
    /// word list is read ahead of that (`viewDidAppear`), off the main thread.
    private lazy var swipes = SwipeTyping(input: input)
    /// A decoder frequency for each habitual word, by how often it was used.
    private var habitualFrequencies: [String: Int] = [:]
    /// Whether a word the user keeps can be stored (it takes Full Access).
    private var canTeachWords = false
    /// Where taps land on the space bar: counts for the developer screen.
    private var spaceTaps = SpaceTapLog()
    /// Labelled swipe capture for the playground and (opt-in) corrections.
    private let swipeRecorder = SwipeRecorder()
    /// Voice typing; built when the microphone key is first tapped.
    private var voice: VoiceRecognizer?

    private func appendDebug(_ line: String) {
        guard !debugLabel.isHidden else { return }
        debugLines.append(line)
        if debugLines.count > 6 { debugLines.removeFirst(debugLines.count - 6) }
        debugLabel.text = debugLines.joined(separator: "\n")
    }

    /// Dictionary facts for the word being composed and for each candidate
    /// offered. This is what makes a dictionary-quality report actionable:
    /// a corpus typo and a rare real word look identical in the bar, but their
    /// frequencies differ by orders of magnitude (бөйна 30 vs байна 8.6M).
    private func appendWordDebug(word: String, suggestions: [Suggestion]) {
        guard !debugLabel.isHidden, !word.isEmpty else { return }
        let typed = word.lowercased()
        var flags: [String] = []
        if excludedWords.contains(typed) { flags.append("EXCL") }
        if userWordSet.contains(typed) { flags.append("USER") }
        if !input.engine.contains(typed) { flags.append("UNKNOWN") }
        appendDebug("«\(typed)» f=\(frequencyText(typed))"
                    + (flags.isEmpty ? "" : " " + flags.joined(separator: ",")))
        let candidates = suggestions
            .filter { !$0.isLiteral }
            .map { "\($0.text)\($0.isAutocorrect ? "*" : "")=\(frequencyText($0.text.lowercased()))" }
        if !candidates.isEmpty {
            appendDebug("→ " + candidates.joined(separator: " "))
        }
    }

    private func frequencyText(_ word: String) -> String {
        debugLexicon.frequency(of: word).map(String.init) ?? "—"
    }

    private func configureDebugOverlay(enabled: Bool) {
        if debugLabel.superview == nil {
            debugLabel.numberOfLines = 6
            debugLabel.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
            debugLabel.textColor = .yellow
            debugLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
            debugLabel.isUserInteractionEnabled = false
            debugLabel.layer.zPosition = 1000
            view.addSubview(debugLabel)
            debugLabel.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                debugLabel.topAnchor.constraint(equalTo: view.topAnchor),
                debugLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                debugLabel.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.62),
            ])
        }
        debugLabel.isHidden = !enabled
        keyboardView.onTouchDebug = enabled ? { [weak self] line in self?.appendDebug(line) } : nil
        (view as? DiagnosticInputView)?.debugEnabled = enabled
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        input = InputController(
            proxy: TextDocumentProxyAdapter(controller: self),
            engine: CorrectionEngine(lexicon: Dictionaries.bundled())
        )
        keyboardView = KeyboardView()
        // Show the host .keyboard material through a ~1% same-tone veil for the
        // seam-free resting look. See KeyboardView.usesHostMaterial.
        keyboardView.usesHostMaterial = true
        keyboardView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyboardView)
        let top = keyboardView.topAnchor.constraint(equalTo: view.topAnchor)
        keyboardTop = top
        NSLayoutConstraint.activate([
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            top,
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        keyboardView.onKey = { [weak self] key in
            guard let self else { return }
            if self.emojiSearchInput != nil {
                self.handleEmojiSearchKey(key.action)
                return
            }
            if key.action == .emoji {
                self.showEmojiPanel()
                return
            }
            if key.action == .dictation {
                self.toggleVoice()
                return
            }
            self.input.handle(key.action)
        }
        keyboardView.onCapsLock = { [weak self] in
            self?.input.engageCapsLock()
        }
        keyboardView.onNextKeyboard = { [weak self] keyView in
            guard let self else { return }
            self.handleInputModeList(from: keyView, with: UIEvent())
        }
        keyboardView.onSuggestion = { [weak self] suggestion in
            self?.input.applySuggestion(suggestion)
        }
        input.onLearnWord = { [weak self] word in
            guard let self, let store = UserStore.shared() else { return }
            store.addWord(word)
            self.reloadSharedData() // engine now knows the word
        }
        keyboardView.onSelectInputMode = { [weak self] mode in
            guard let self else { return }
            // Persist so the app's setting follows and the next appearance
            // keeps the choice (silently stays in-session without Full Access).
            AppGroup.sharedDefaults?.set(mode.rawValue, forKey: InputSettings.Keys.inputMode)
            self.applyInputMode(mode)
            self.appendDebug("MODE \(mode.rawValue)")
        }
        keyboardView.onExcludeWord = { [weak self] suggestion in
            guard let self else { return }
            let word = suggestion.text.lowercased()
            guard let store = UserStore.shared() else {
                // No Full Access, no shared container — say so rather than
                // silently doing nothing.
                self.appendDebug("EXCLUDE \(word) FAILED: no store")
                return
            }
            store.excludeWord(word)
            self.personal?.forget(word)
            self.pendingUsage.removeAll { $0.word == word || $0.previous == word }
            self.swipes.forget(word)
            self.reloadSharedData() // engine now filters the word out
            self.appendDebug("EXCLUDED \(word)")
            self.refresh()
        }
        keyboardView.onGesture = { [weak self] stroke in
            guard let self else { return false }
            let started = CACurrentMediaTime()
            let outcome = self.swipes.commit(stroke)
            let elapsed = (CACurrentMediaTime() - started) * 1000
            self.swipeRecorder.layoutWidth = self.keyboardView.bounds.width
            guard let outcome else {
                self.appendDebug(String(format: "SWIPE: no match (%.1fms)", elapsed))
                self.swipeRecorder.gestureUnread(stroke: stroke, touchOffset: self.swipes.touchOffset)
                return false
            }
            if let revised = outcome.revisedPrevious { self.appendDebug("REVISED → \(revised)") }
            self.appendDebug(String(format: "SWIPE %.1fms dy%+.2f → ", elapsed, outcome.touchOffset.dy)
                             + outcome.candidates.map(\.word).joined(separator: " "))
            self.swipeRecorder.gestureCommitted(
                stroke: stroke, candidates: outcome.candidates, committed: outcome.committed,
                revisedPrevious: outcome.revisedPrevious, touchOffset: outcome.touchOffset
            )
            return true
        }
        input.onGestureReplaced = { [weak self] replacement in
            guard let self else { return }
            self.swipeRecorder.gestureReplaced(with: replacement)
            // With learning off only the button beside the bar teaches.
            if self.input.settings.learnFromTyping { self.swipes.correct(to: replacement) }
        }
        input.onGestureCorrected = { [weak self] _, meant in
            guard let self else { return }
            self.swipeRecorder.gestureReplaced(with: meant)
            self.swipes.correct(to: meant)
            self.keyboardView.confirmSwipeLearned()
            self.appendDebug("LEARNED \(meant)")
        }
        keyboardView.onCorrectSwipe = { [weak self] in
            guard let self else { return }
            if self.input.correctingGesture == nil {
                self.input.beginCorrectingGesture()
            } else {
                self.input.cancelCorrectingGesture()
            }
        }
        swipes.touchOffset = TouchOffset.load(from: .standard)
        swipes.onTouchOffset = { $0.save(to: .standard) }
        swipes.onLesson = { UserStore.shared()?.record($0) }
        input.onGestureDeleted = { [weak self] _ in
            self?.swipeRecorder.gestureDeleted()
        }
        input.onWordCommitted = { [weak self] word, source in
            self?.swipeRecorder.wordCommitted(word, source: source)
        }
        input.mayLearn = { [weak self] in
            guard let kind = self?.textDocumentProxy.keyboardType else { return true }
            return kind != .URL && kind != .emailAddress
        }
        input.onWordFinished = { [weak self] word, previous in
            self?.learn(word, after: previous)
        }
        keyboardView.onGesturePreview = { [weak self] stroke in
            guard let self else { return }
            self.swipes.preview(stroke)
            // Bar only — see previewGesture: a full refresh would re-render
            // every key mid-stroke.
            self.keyboardView.showSuggestions(self.input.suggestions)
        }
        keyboardView.onGestureAborted = { [weak self] in
            self?.input.clearGesturePreview()
        }
        keyboardView.onSpaceTouch = { [weak self] aboveEdge in
            guard let self else { return }
            let size = self.keyboardView.bounds.size
            // Portrait only: in landscape the system's bar is elsewhere. Not in
            // emoji search, whose shorter keyboard would start the counts over.
            guard size.width < 568, self.emojiSearchInput == nil else { return }
            self.spaceTaps.recordTap(aboveEdge: aboveEdge, width: size.width, keyboardHeight: size.height)
        }
        input.onMissedSpace = { [weak self] restored in
            self?.spaceTaps.recordMissedSpace(restored: restored)
        }
        keyboardView.onCursorMove = { [weak self] steps in
            guard let self, self.emojiSearchInput == nil else { return }
            self.input.moveCursor(by: steps)
        }
        input.onVoiceInterrupted = { [weak self] in
            self?.voice?.cancel()
        }
        input.onStateChange = { [weak self] in
            self?.refresh()
        }
        syncAppearance()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: Self, _) in
            self.syncAppearance()
        }
        refresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        neuterSystemGestureInterference()
        // iOS adapts keyboard appearance to the content behind it (e.g.
        // scrolling dark content under the keyboard flips the system
        // keyboard dark even on a light system theme) and also settles the
        // proxy's appearance only AFTER presentation — but never notifies
        // extensions of either. The values themselves do update, so poll
        // them while visible; syncAppearance only acts on change, making
        // each tick two enum reads and a compare.
        syncAppearance()
        appearancePoll?.invalidate()
        appearancePoll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.syncAppearance()
            self?.input.dropClearedComposition()
        }
        if keyboardView.swipeTypingEnabled { GestureDecoder.preload() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        appearancePoll?.invalidate()
        appearancePoll = nil
        input.settle()
        voice?.unload()
        if let store = UserStore.shared() { flushUsage(to: store) }
        spaceTaps.save(to: AppGroup.sharedDefaults)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        syncAppearance()
    }

    /// System gate/gesture recognizers live on the keyboard window AND the
    /// hosting views between it and our view; any of them can delay or
    /// cancel touches (edge keys, gaps). Neuter the whole chain — public
    /// API only — and re-apply on appearance/text changes since the system
    /// can re-attach them.
    private func neuterSystemGestureInterference() {
        var current: UIView? = view
        while let node = current {
            node.gestureRecognizers?.forEach {
                $0.delaysTouchesBegan = false
                $0.delaysTouchesEnded = false
                $0.cancelsTouchesInView = false
            }
            current = node.superview
        }
        view.window?.gestureRecognizers?.forEach {
            $0.delaysTouchesBegan = false
            $0.delaysTouchesEnded = false
            $0.cancelsTouchesInView = false
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateHeight()
        keyboardView.showsGlobeKey = needsInputModeSwitchKey
        syncAppearance()
        syncFieldKind()
        reloadSharedData()
        spaceTaps = .load(from: AppGroup.sharedDefaults)
        input.synchronize()
        // Lets the app's home screen show "enabled, with Full Access".
        KeyboardStatus.recordAppearance(hasFullAccess: hasFullAccess, in: AppGroup.sharedDefaults)
    }

    /// Pull settings, personal words, and shortcuts from the App Group.
    /// Without Full Access the store is unreachable and the keyboard simply
    /// runs on the bundled dictionary.
    private func reloadSharedData() {
        input.settings = InputSettings.load(from: AppGroup.sharedDefaults)
        keyboardView.playsSounds = input.settings.keySounds
        keyboardView.playsHaptics = input.settings.keyHaptics
        let newLatinMap = TransliterationMap.load(from: AppGroup.sharedDefaults)
        let newKeywords = EmojiUserKeywords.load(from: AppGroup.sharedDefaults)
        if newLatinMap != latinMap || newKeywords != emojiUserKeywords {
            emojiSearchCache = nil
        }
        latinMap = newLatinMap
        emojiUserKeywords = newKeywords
        syncDictationKey()
        syncInputModeViews()
        swipeRecorder.recordsCorrections = input.settings.swipeRecordCorrections
        swipeRecorder.store = SwipeRecordingStore.shared()
        SwipeTrailStyle.adoptCurrentDefaults(in: AppGroup.sharedDefaults)
        keyboardView.swipeTrailStyle = SwipeTrailStyle.load(from: AppGroup.sharedDefaults)
        configureDebugOverlay(enabled: input.settings.debugOverlay)
        if let store = UserStore.shared() {
            flushUsage(to: store)
            let newExcluded = store.excludedWords()
            var userWords = store.words().map {
                (word: $0, frequency: GestureDecoder.userWordFrequency)
            }
            // Unknown words the user kept typing (PersonalModel.promotionCount
            // times, never corrected away) count as their words: known, and
            // swipeable.
            userWords += loadPersonal(from: store, taught: Set(userWords.map(\.word)), excluded: newExcluded)
                .map { (word: $0, frequency: Self.promotedWordFrequency) }
            let newUserWords = Set(userWords.map(\.word))
            // A word taught to the keyboard is swipeable at once, one used
            // often is read ahead of its look-alikes, and a removed one cannot
            // return by way of a swipe.
            swipes.setVocabulary(
                personal: habitualFrequencies.merging(
                    newUserWords.map { ($0, GestureDecoder.userWordFrequency) }, uniquingKeysWith: max
                ),
                excluding: newExcluded
            )
            // Each lesson is stored as it is learned, so this drops none.
            swipes.memory = SwipeMemory(lessons: store.swipeLessons())
            excludedWords = newExcluded
            userWordSet = newUserWords
            userLexicon = userWords.isEmpty ? nil : MemoryLexicon(entries: userWords)
            canTeachWords = hasFullAccess
            input.engine = makeEngine(userLexicon: userLexicon)
            input.shortcuts = store.shortcutMap()
        } else {
            userLexicon = nil
            canTeachWords = false
            input.engine = makeEngine(userLexicon: nil)
        }
    }

    /// Load what was learned, capped for memory. Returns the unknown words
    /// that have earned their place (`LearnedVocabulary.promoted`).
    private func loadPersonal(from store: UserStore, taught: Set<String>, excluded: Set<String>) -> [String] {
        guard input.settings.learnFromTyping else {
            personal = nil
            habitual = nil
            habitualFrequencies = [:]
            return []
        }
        let model = PersonalModel(
            unigrams: store.learnedWords(limit: Self.personalWordLimit)
                .filter { !excluded.contains($0.word) },
            bigrams: store.learnedBigrams(limit: Self.personalPairLimit)
                .filter { !excluded.contains($0.word) && !excluded.contains($0.previous) }
        )
        personal = model
        let vocabulary = LearnedVocabulary(
            model: model, dictionary: Dictionaries.bundled(), taught: taught, excluded: excluded,
            promotedLimit: Self.personalWordLimit, habitualLimit: Self.habitualLimit
        )
        habitual = vocabulary.habitual.isEmpty ? nil : MemoryLexicon(
            entries: vocabulary.habitual.map { (word: $0, frequency: Self.promotedWordFrequency) }
        )
        habitualFrequencies = Dictionary(uniqueKeysWithValues: vocabulary.habitual.map {
            ($0, GestureDecoder.habitualFrequency(count: model.count(of: $0)))
        })
        return vocabulary.promoted
    }

    /// Record a finished word (and the one before it) unless learning is off.
    /// Fields whose words aren't language (addresses) never get this far: see
    /// `mayLearn`.
    private func learn(_ word: String, after previous: String?) {
        guard let personal, input.settings.learnFromTyping,
              let normalized = PersonalModel.normalize(word),
              !excludedWords.contains(normalized) else { return }
        let before = previous.flatMap(PersonalModel.normalize)
        personal.record(normalized, after: before)
        pendingUsage.append((normalized, before))
        if pendingUsage.count >= Self.usageFlushBatch, let store = UserStore.shared() {
            flushUsage(to: store)
        }
    }

    private func flushUsage(to store: UserStore) {
        guard !pendingUsage.isEmpty else { return }
        store.recordUsage(pendingUsage)
        pendingUsage.removeAll()
    }

    /// Switch layers in place: controller state, engine, keys.
    private func applyInputMode(_ mode: InputMode) {
        input.setInputMode(mode)
        input.engine = makeEngine(userLexicon: userLexicon)
        syncInputModeViews()
        refresh()
    }

    /// Swipe decodes against the Cyrillic letter geometry; the Latin layer
    /// has none to offer yet.
    private func syncInputModeViews() {
        let latin = input.settings.inputMode == .latin
        keyboardView.inputMode = input.settings.inputMode
        keyboardView.swipeTypingEnabled = input.settings.swipeTyping && !latin
    }

    /// The user's Latin→Cyrillic table, refreshed with the settings.
    private var latinMap: TransliterationMap = .default

    /// The engine for the current input mode over the same dictionary.
    private func makeEngine(userLexicon: MemoryLexicon?) -> any SuggestionEngine {
        switch input.settings.inputMode {
        case .cyrillic:
            return CorrectionEngine(
                lexicon: Dictionaries.bundled(),
                userLexicon: userLexicon,
                excludedWords: excludedWords,
                personal: personal,
                habitual: habitual,
                correctsWeaklyKnown: canTeachWords
            )
        case .latin:
            return TransliterationEngine(
                lexicon: Dictionaries.bundled(),
                userLexicon: userLexicon,
                map: latinMap,
                excludedWords: excludedWords,
                personal: personal,
                habitual: habitual
            )
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        updateHeight(forWidth: size.width)
    }

    /// The caret moved or a selection changed (a tap elsewhere, a double-tap on
    /// a word). Everything the controller held about the previous word — an owed
    /// space, a swiped word queued for whole-word deletion — refers to a place
    /// the caret has left, so re-derive from the document instead.
    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        input.synchronize()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        syncAppearance()
        syncFieldKind() // moving to another field arrives here too
        neuterSystemGestureInterference()
        input.synchronize()
    }

    /// The number pad's few characters follow what the field declares it
    /// holds. KeyboardView rebuilds only when the set actually changes.
    private func syncFieldKind() {
        let kind = FieldKind(
            keyboardType: textDocumentProxy.keyboardType,
            contentType: textDocumentProxy.textContentType
        )
        keyboardView.numpadSymbols = kind.numpadSymbols
        keyboardView.showsEmojiKey = FieldKind.acceptsEmoji(keyboardType: textDocumentProxy.keyboardType)
    }

    // MARK: - Voice typing

    /// The microphone key is there only when it works. iOS gives a keyboard no
    /// microphone without Full Access, and only the app can ask for it.
    private func syncDictationKey() {
        keyboardView.showsDictationKey = input.settings.voiceTyping && hasFullAccess && VoiceRecognizer.isAvailable
        // Ours is enough: iOS then leaves its own microphone out.
        hasDictationKey = keyboardView.showsDictationKey
    }

    private func toggleVoice() {
        if let voice, voice.state != .idle {
            voice.stop()
            return
        }
        // Taken back since the keyboard opened: the key goes, nothing to say.
        guard VoiceRecognizer.isAvailable else {
            appendDebug("VOICE no microphone permission")
            syncDictationKey()
            return
        }
        let voice = voice ?? makeVoice()
        voice.playsHaptics = keyboardView.playsHaptics
        voice.start()
    }

    private func makeVoice() -> VoiceRecognizer {
        let voice = VoiceRecognizer(host: view)
        voice.onStateChange = { [weak self] state in
            guard let self else { return }
            switch state {
            case .starting: self.input.beginVoice()
            case .idle: self.input.endVoice()
            case .listening, .finishing: break
            }
            self.keyboardView.voiceState = state
        }
        voice.onUpdate = { [weak self] in self?.input.typeVoice($0) }
        voice.onFailure = { [weak self] _ in
            self?.keyboardView.showNotice("Дуу таних боломжгүй байна")
        }
        voice.onDebug = { [weak self] in self?.appendDebug($0) }
        self.voice = voice
        return voice
    }

    // MARK: - Emoji

    /// Recents live in the shared defaults when the keyboard can reach them
    /// (so the app's "clear" works), else in the extension's own.
    private var emojiRecents: EmojiRecents {
        let shared = hasFullAccess ? AppGroup.sharedDefaults : nil
        return EmojiRecents(defaults: shared ?? .standard)
    }

    private func showEmojiPanel() {
        let panel = emojiPanel ?? makeEmojiPanel()
        panel.appearance = keyboardView.appearance
        panel.playsHaptics = keyboardView.playsHaptics
        panel.playsSounds = keyboardView.playsSounds
        panel.lettersTitle = input.settings.inputMode == .latin ? "ABC" : "АБВ"
        panel.isHidden = false
        keyboardView.isHidden = true
        showingEmoji = true
        updateHeight()
        view.layoutIfNeeded()
        let catalog = Self.emojiCatalog
        panel.reload(catalog: catalog, recents: emojiRecents.shown(fallback: catalog.defaultRecents))
    }

    private func hideEmojiPanel() {
        guard showingEmoji else { return }
        endEmojiSearch()
        showingEmoji = false
        emojiPanel?.isHidden = true
        keyboardView.isHidden = false
        updateHeight()
        refresh()
    }

    /// The panel's field is tapped: its top stays, our keys come up under it.
    private func beginEmojiSearch() {
        guard let panel = emojiPanel, emojiSearchInput == nil else { return }
        emojiSearchInput = EmojiSearchInput()
        panel.beginSearch()
        EmojiPanelView.arrange(keyboard: keyboardView, under: panel, searching: true)
        keyboardView.swipeTypingEnabled = false // a swipe would type into the host
        keyboardTop?.constant = EmojiPanelView.searchKeysTop
        keyboardView.isHidden = false
        updateEmojiSearch()
    }

    private func endEmojiSearch() {
        guard emojiSearchInput != nil else { return }
        emojiSearchInput = nil
        emojiPanel?.endSearch()
        if let panel = emojiPanel {
            EmojiPanelView.arrange(keyboard: keyboardView, under: panel, searching: false)
        }
        syncInputModeViews() // swipe typing back as the settings say
        keyboardTop?.constant = 0
        keyboardView.isHidden = true // the panel is showing again
        refresh()
    }

    private func handleEmojiSearchKey(_ action: Key.Action) {
        guard var search = emojiSearchInput else { return }
        let outcome = search.handle(action)
        emojiSearchInput = search
        switch outcome {
        case .changed: updateEmojiSearch()
        case .done: endEmojiSearch()
        case .ignored: break
        }
    }

    /// Redraw the keys for the search's layer/shift and show its results;
    /// nothing matching (or nothing typed yet) shows the recents.
    private func updateEmojiSearch() {
        guard let search = emojiSearchInput, let panel = emojiPanel else { return }
        keyboardView.update(layer: search.layer, shift: search.shift)
        let recents = emojiRecents.shown(fallback: Self.emojiCatalog.defaultRecents)
        let found = emojiSearch.search(search.query, boost: recents)
        panel.showSearch(query: search.query, results: found.isEmpty ? recents : found)
    }

    private func makeEmojiPanel() -> EmojiPanelView {
        let panel = EmojiPanelView()
        panel.usesHostMaterial = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            panel.topAnchor.constraint(equalTo: view.topAnchor),
            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        panel.onEmoji = { [weak self] emoji in
            guard let self else { return }
            self.input.insertEmoji(emoji)
            self.emojiRecents.record(emoji)
        }
        panel.onDelete = { [weak self] in
            self?.input.handle(.backspace)
        }
        panel.onDismiss = { [weak self] in
            self?.hideEmojiPanel()
        }
        panel.onBack = { [weak self] in
            self?.hideEmojiPanel() // search and panel both go: the letters
        }
        panel.onSearch = { [weak self] in
            self?.beginEmojiSearch()
        }
        panel.onClearSearch = { [weak self] in
            guard let self, self.emojiSearchInput != nil else { return }
            self.emojiSearchInput?.clear()
            self.updateEmojiSearch()
        }
        emojiPanel = panel
        return panel
    }

    /// Assign only on change: KeyboardView re-renders every key on
    /// appearance change, and syncAppearance runs on every layout pass.
    private func syncAppearance() {
        let resolved = resolvedAppearance()
        if keyboardView.appearance != resolved {
            keyboardView.appearance = resolved
        }
        emojiPanel?.appearance = resolved
    }

    /// See ThemeTracker for why neither value can be trusted alone.
    private func resolvedAppearance() -> UIKeyboardAppearance {
        let field: ThemeTracker.Theme? = switch textDocumentProxy.keyboardAppearance ?? .default {
        case .dark: .dark
        case .light: .light
        default: nil
        }
        let style: ThemeTracker.Theme = traitCollection.userInterfaceStyle == .dark ? .dark : .light
        return themeTracker.resolve(field: field, view: style) == .dark ? .dark : .light
    }

    private func refresh() {
        // Emoji search owns the keys while it is up.
        guard emojiSearchInput == nil else { return }
        // Keys re-render immediately; the suggestion bar follows when the
        // engine answers. Typing stays responsive however slow the query is.
        keyboardView.update(layer: input.layer, shift: input.shiftState)
        keyboardView.swipeCorrection = input.correctingGesture != nil ? .active
            : input.canCorrectGesture ? .offered : .none
        let (word, compute) = input.suggestionComputation()
        suggestionScheduler.schedule(compute: compute) { [weak self] list in
            guard let self, word == self.input.currentWord else { return }
            self.input.acceptComputedSuggestions(list, for: word)
            self.keyboardView.showSuggestions(self.input.suggestions)
            self.appendWordDebug(word: word, suggestions: self.input.suggestions)
        }
    }

    private func updateHeight(forWidth width: CGFloat? = nil) {
        // Before the view has a window its screen is the main one: a keyboard
        // extension on iPhone has no other.
        let screen = view.window?.screen ?? UIScreen.main
        let metrics = KeyboardMetrics.forWidth(width ?? view.bounds.width, on: screen)
        let height = showingEmoji ? metrics.emojiPanelHeight : metrics.keyboardHeight
        if let heightConstraint {
            heightConstraint.constant = height
        } else {
            let constraint = view.heightAnchor.constraint(equalToConstant: height)
            constraint.priority = .init(999)
            constraint.isActive = true
            heightConstraint = constraint
        }
    }
}


/// Host input view that reports where the system routes each touch.
final class DiagnosticInputView: UIInputView {
    var onDebug: ((String) -> Void)?
    var debugEnabled = false
    private var hits = 0, begans = 0, cancels = 0

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let result = super.hitTest(point, with: event)
        if debugEnabled, event?.type == .touches {
            hits += 1
            let name = result.map { String(describing: type(of: $0)) } ?? "nil"
            onDebug?("H\(hits) (\(Int(point.x)),\(Int(point.y))) → \(name)")
        }
        return result
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if debugEnabled {
            begans += 1
            onDebug?("HOST began \(begans) (reached host, not keyboard)")
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        if debugEnabled {
            cancels += 1
            onDebug?("HOST cancelled \(cancels)")
        }
    }
}
