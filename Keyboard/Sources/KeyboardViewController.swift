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
    private lazy var emojiSearch = EmojiSearch.bundled(catalog: Self.emojiCatalog, latin: latinMap)
    /// The keys' top edge: 0, or under the search field in emoji search.
    private var keyboardTop: NSLayoutConstraint?
    /// When the keyboard itself last wrote into the host, so the selection
    /// change that write causes isn't taken for the user tapping the field.
    private var lastOwnEdit: CFTimeInterval = 0
    /// The host's text around the caret while emoji search is up. iOS tells
    /// a keyboard nothing when the user taps the field, so a change here
    /// that the keyboard didn't make is how that tap is noticed.
    private var searchContext: String?

    private func hostContext() -> String {
        let proxy = textDocumentProxy
        return (proxy.documentContextBeforeInput ?? "") + "\u{1}"
            + (proxy.selectedText ?? "") + "\u{1}" + (proxy.documentContextAfterInput ?? "")
    }

    /// The user went back to the text (tapped the field, moved the caret):
    /// leave search and the panel for the letters, as iOS does (owner,
    /// builds 146–147). Our own inserts are allowed half a second to settle.
    private func leaveEmojiSearchIfHostMoved() {
        guard emojiSearchInput != nil else { return }
        let context = hostContext()
        if CACurrentMediaTime() - lastOwnEdit <= 0.5 {
            searchContext = context
            return
        }
        guard context != searchContext else { return }
        appendDebug("EMOJI SEARCH: host moved → letters")
        hideEmojiPanel()
    }
    /// Only what this OS can draw; computed once, on first open.
    private static let emojiCatalog = EmojiCatalog.bundled.drawable()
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
    /// Only touched when the overlay is on, so the mmap stays unopened for
    /// everyone else.
    private lazy var debugLexicon: any Lexicon = Dictionaries.bundled()
    /// Built on the first swipe, not at launch: parsing the 40K word list costs
    /// ~190 ms and users with swipe off must not pay for it. Dropped whenever
    /// personal or removed words change, so a word taught to the keyboard is
    /// swipeable immediately and a banished one cannot return via a gesture.
    /// The parse itself is cached inside GestureDecoder, so rebuilding is cheap.
    private var gestureDecoderCache: GestureDecoder?
    /// Labelled swipe capture for the playground and (opt-in) corrections.
    private let swipeRecorder = SwipeRecorder()

    private var gestureDecoder: GestureDecoder? {
        if let cached = gestureDecoderCache { return cached }
        let decoder = GestureDecoder.bundled(
            extraWords: Array(userWordSet), excluding: excludedWords
        )
        gestureDecoderCache = decoder
        return decoder
    }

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
            self.reloadSharedData() // engine now filters the word out
            self.appendDebug("EXCLUDED \(word)")
            self.refresh()
        }
        keyboardView.onGesture = { [weak self] stroke in
            guard let self else { return false }
            guard let decoder = self.gestureDecoder else {
                self.appendDebug("SWIPE: no decoder")
                return false
            }
            let started = CACurrentMediaTime()
            // Four, so three alternatives remain after the best one is
            // committed — the bar has three columns to fill.
            let candidates = decoder.decode(stroke, limit: 4)
            let elapsed = (CACurrentMediaTime() - started) * 1000
            guard !candidates.isEmpty else {
                self.appendDebug(String(format: "SWIPE: no match (%.1fms)", elapsed))
                return false
            }
            self.appendDebug(String(format: "SWIPE %.1fms → ", elapsed)
                             + candidates.map(\.word).joined(separator: " "))
            self.input.applyGesture(candidates)
            // After the commit, so `committed` is what the text now says.
            self.swipeRecorder.layoutWidth = self.keyboardView.bounds.width
            self.swipeRecorder.gestureCommitted(
                stroke: stroke, candidates: candidates,
                committed: self.input.currentWord.isEmpty ? candidates[0].word : self.input.currentWord
            )
            return true
        }
        input.onGestureReplaced = { [weak self] replacement in
            self?.swipeRecorder.gestureReplaced(with: replacement)
        }
        input.onGestureDeleted = { [weak self] _ in
            self?.swipeRecorder.gestureDeleted()
        }
        input.onWordCommitted = { [weak self] word, source in
            self?.swipeRecorder.wordCommitted(word, source: source)
        }
        keyboardView.onGesturePreview = { [weak self] stroke in
            guard let self, let decoder = self.gestureDecoder else { return }
            self.input.previewGesture(decoder.decode(stroke, limit: 3))
            // Bar only — see previewGesture: a full refresh would re-render
            // every key mid-stroke.
            self.keyboardView.showSuggestions(self.input.suggestions)
        }
        keyboardView.onGestureAborted = { [weak self] in
            self?.input.clearGesturePreview()
        }
        keyboardView.onCursorMove = { [weak self] steps in
            guard let self, self.emojiSearchInput == nil else { return }
            self.input.moveCursor(by: steps)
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
            self?.leaveEmojiSearchIfHostMoved() // the tap iOS doesn't report
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        appearancePoll?.invalidate()
        appearancePoll = nil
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
        latinMap = TransliterationMap.load(from: AppGroup.sharedDefaults)
        syncInputModeViews()
        swipeRecorder.recordsCorrections = input.settings.swipeRecordCorrections
        swipeRecorder.store = SwipeRecordingStore.shared()
        SwipeTrailStyle.adoptCurrentDefaults(in: AppGroup.sharedDefaults)
        keyboardView.swipeTrailStyle = SwipeTrailStyle.load(from: AppGroup.sharedDefaults)
        configureDebugOverlay(enabled: input.settings.debugOverlay)
        if let store = UserStore.shared() {
            let userWords = store.words().map {
                (word: $0, frequency: GestureDecoder.userWordFrequency)
            }
            let newExcluded = store.excludedWords()
            let newUserWords = Set(userWords.map(\.word))
            // Only rebuild when the word lists actually moved: reloadSharedData
            // runs on every appearance, and rebuilding the gesture index on each
            // one would be pure waste.
            if newExcluded != excludedWords || newUserWords != userWordSet {
                gestureDecoderCache = nil
            }
            excludedWords = newExcluded
            userWordSet = newUserWords
            userLexicon = userWords.isEmpty ? nil : MemoryLexicon(entries: userWords)
            input.engine = makeEngine(userLexicon: userLexicon)
            input.shortcuts = store.shortcutMap()
        } else {
            userLexicon = nil
            input.engine = makeEngine(userLexicon: nil)
        }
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
                excludedWords: excludedWords
            )
        case .latin:
            return TransliterationEngine(
                lexicon: Dictionaries.bundled(),
                userLexicon: userLexicon,
                map: latinMap,
                excludedWords: excludedWords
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
        leaveEmojiSearchIfHostMoved()
        input.synchronize()
    }

    override func selectionWillChange(_ textInput: UITextInput?) {
        super.selectionWillChange(textInput)
        leaveEmojiSearchIfHostMoved()
    }

    override func textWillChange(_ textInput: UITextInput?) {
        super.textWillChange(textInput)
        leaveEmojiSearchIfHostMoved()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        leaveEmojiSearchIfHostMoved()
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
        keyboardView.hidesSuggestionBar = true
        keyboardView.returnKeyIsDone = true
        keyboardView.swipeTypingEnabled = false // a swipe would type into the host
        keyboardTop?.constant = EmojiPanelView.searchKeysTop
        keyboardView.calloutHeadroom = EmojiPanelView.searchKeysTop
        keyboardView.isHidden = false
        // Keys in front, so top-row callouts draw over the results row. The
        // keys' own bounds start below the panel's controls, so touches up
        // there still reach the panel.
        view.bringSubviewToFront(keyboardView)
        searchContext = hostContext()
        updateEmojiSearch()
    }

    private func endEmojiSearch() {
        guard emojiSearchInput != nil else { return }
        emojiSearchInput = nil
        emojiPanel?.endSearch()
        keyboardView.hidesSuggestionBar = false
        keyboardView.returnKeyIsDone = false
        syncInputModeViews() // swipe typing back as the settings say
        keyboardTop?.constant = 0
        keyboardView.calloutHeadroom = 0
        keyboardView.isHidden = true // the panel is showing again
        if let panel = emojiPanel { view.bringSubviewToFront(panel) }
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
            self.lastOwnEdit = CACurrentMediaTime()
            self.input.insertEmoji(emoji)
            self.searchContext = self.hostContext()
            self.emojiRecents.record(emoji)
        }
        panel.onDelete = { [weak self] in
            self?.input.handle(.backspace)
        }
        panel.onDismiss = { [weak self] in
            self?.hideEmojiPanel()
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

    /// Hosts usually report .default, which must resolve against the actual
    /// interface style — mapping it to light bleeds the wrong theme in dark
    /// apps (and vice versa).
    private func resolvedAppearance() -> UIKeyboardAppearance {
        switch textDocumentProxy.keyboardAppearance ?? .default {
        case .dark: return .dark
        case .light: return .light
        default:
            return traitCollection.userInterfaceStyle == .dark ? .dark : .light
        }
    }

    private func refresh() {
        // Emoji search owns the keys while it is up.
        guard emojiSearchInput == nil else { return }
        // Keys re-render immediately; the suggestion bar follows when the
        // engine answers. Typing stays responsive however slow the query is.
        keyboardView.update(layer: input.layer, shift: input.shiftState)
        let (word, compute) = input.suggestionComputation()
        suggestionScheduler.schedule(compute: compute) { [weak self] list in
            guard let self, word == self.input.currentWord else { return }
            self.input.acceptComputedSuggestions(list, for: word)
            self.keyboardView.showSuggestions(self.input.suggestions)
            self.appendWordDebug(word: word, suggestions: self.input.suggestions)
        }
    }

    private func updateHeight(forWidth width: CGFloat? = nil) {
        let metrics = KeyboardMetrics.forWidth(width ?? view.bounds.width)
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
