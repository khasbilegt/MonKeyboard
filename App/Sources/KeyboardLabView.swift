import SwiftUI
import MonKeyboardKit

/// Hosts the real keyboard (same KeyboardView + InputController the extension
/// uses) inside the app, typing into an in-memory buffer. This is the
/// automated visual/behavioral test surface: the iOS 26 simulator cannot
/// activate third-party keyboard extensions, so UI tests drive the Lab.
@MainActor
final class KeyboardLabModel: ObservableObject {
    @Published var text = ""
    /// nil follows the system appearance (the default); the toggle pins it.
    @Published var manualDark: Bool?
    /// Stands in for the field type a host app would declare, so the number
    /// pad's per-field characters can be tried here.
    @Published var fieldKind: FieldKind = .text

    let proxy = BufferTextProxy()
    /// Same async suggestion pipeline as the extension — the Lab must lag
    /// (or not) exactly like the real keyboard.
    let suggestionScheduler = SuggestionScheduler()
    private(set) lazy var input = InputController(
        proxy: proxy,
        engine: CorrectionEngine(lexicon: Dictionaries.bundled())
    )

    private(set) lazy var swipes = SwipeTyping(input: input)

    /// Mirror of KeyboardViewController.reloadSharedData() — the Lab behaves
    /// exactly like the extension, including user words and shortcuts.
    func reloadSharedData() {
        input.onLearnWord = { [weak self] word in
            UserStore.shared()?.addWord(word)
            self?.reloadSharedData()
        }
        input.settings = InputSettings.load(from: AppGroup.sharedDefaults)
        inputMode = input.settings.inputMode
        let userWords = UserStore.shared()?.words().map { (word: $0, frequency: 40_000) } ?? []
        let userLexicon = userWords.isEmpty ? nil : MemoryLexicon(entries: userWords)
        switch input.settings.inputMode {
        case .cyrillic:
            input.engine = CorrectionEngine(lexicon: Dictionaries.bundled(), userLexicon: userLexicon)
        case .latin:
            input.engine = TransliterationEngine(
                lexicon: Dictionaries.bundled(), userLexicon: userLexicon,
                map: TransliterationMap.load(from: AppGroup.sharedDefaults)
            )
        }
        if let store = UserStore.shared() {
            input.shortcuts = store.shortcutMap()
            swipes.setVocabulary(
                personal: Dictionary(uniqueKeysWithValues: userWords.map { ($0.word, $0.frequency) }),
                excluding: store.excludedWords()
            )
            swipes.memory = SwipeMemory(lessons: store.swipeLessons())
        }
        swipes.onLesson = { UserStore.shared()?.record($0) }
        if input.settings.swipeTyping { GestureDecoder.preload() }
    }
    /// Mirrors the setting so the Lab keyboard draws the chosen layer.
    @Published var inputMode: InputMode = .cyrillic
    /// The emoji panel is up (the keyboard stands taller, as in the extension).
    @Published var showingEmoji = false
    /// Same store choice as the extension with Full Access.
    lazy var emojiRecents = EmojiRecents(defaults: AppGroup.sharedDefaults ?? .standard)
    static let emojiCatalog = EmojiCatalog.bundled.drawable()
    /// Rebuilt per Lab visit, so keywords edited in Settings apply here too.
    lazy var emojiSearch = EmojiSearch.bundled(
        catalog: Self.emojiCatalog, user: EmojiUserKeywords.load(from: AppGroup.sharedDefaults)
    )
    /// Emoji search in progress: the keys type into the panel's field.
    var emojiSearchInput: EmojiSearchInput?
    /// Voice typing, as in the extension.
    var voice: VoiceRecognizer?
}

struct KeyboardLabView: View {
    @StateObject private var model = KeyboardLabModel()
    @Environment(\.colorScheme) private var colorScheme
    /// The phone's screen, which decides the key sizes together with the width.
    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first
    }

    private var isDark: Bool { model.manualDark ?? (colorScheme == .dark) }

    var body: some View {
        GeometryReader { geo in
            let metrics = KeyboardMetrics.forWidth(geo.size.width, on: screen)
            let height = model.showingEmoji ? metrics.emojiPanelHeight : metrics.keyboardHeight
            VStack(spacing: 0) {
                Text(model.text.isEmpty ? "…" : model.text)
                    .font(.title3)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("labOutput")
                    .padding(.horizontal)
                    .padding(.top, 8)
                Spacer(minLength: 0)
                LabKeyboard(model: model, dark: isDark)
                    .frame(width: geo.size.width, height: height)
            }
            .frame(height: geo.size.height, alignment: .bottom)
            .background {
                backdrop(keyboardHeight: height, bottomInset: geo.safeAreaInsets.bottom)
                    .ignoresSafeArea()
            }
        }
        .navigationTitle("Туршиж үзэх")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu("Талбар", systemImage: "character.cursor.ibeam") {
                    Picker("Талбар", selection: $model.fieldKind) {
                        ForEach(FieldKind.allCases, id: \.self) { kind in
                            Text(kind.labTitle).tag(kind)
                        }
                    }
                }
                .accessibilityIdentifier("Талбар")
                Button("Харагдац", systemImage: "circle.lefthalf.filled") { model.manualDark = !isDark }
                    .accessibilityIdentifier("Харагдац")
                Button("Цэвэрлэх", systemImage: "eraser") {
                    while !model.proxy.buffer.isEmpty { model.proxy.deleteBackward() }
                    model.input.synchronize()
                    model.text = ""
                }
                .accessibilityIdentifier("Цэвэрлэх")
            }
        }
        .onAppear { model.reloadSharedData() }
        .onDisappear { model.voice?.unload() }
        .background(ContentSwipeBackDisabled())
    }

    /// The keyboard paints itself only down to the safe area, so its colour
    /// goes on below it to the screen's edge. The change from the screen's
    /// colour happens behind the keyboard: hidden while the keyboard shows,
    /// and a soft fade instead of a hard line if it ever doesn't.
    private func backdrop(keyboardHeight: CGFloat, bottomInset: CGFloat) -> some View {
        let panel = Color(uiColor: KeyboardView.panelColor(dark: isDark))
        let screen = Color(uiColor: .systemBackground)
        return VStack(spacing: 0) {
            screen
            LinearGradient(colors: [screen, panel], startPoint: .top, endPoint: .bottom)
                .frame(height: keyboardHeight)
            panel.frame(height: bottomInset)
        }
    }
}

/// The Lab sits in a navigation stack, whose swipe-back-from-anywhere pan
/// (iOS 26) claims any rightward drag and cancels the keyboard's touch — so
/// space-bar cursor mode and swipe typing could only ever go left here. The
/// real keyboard has no navigation stack around it. Edge swipe-back stays.
private struct ContentSwipeBackDisabled: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = false
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = true
        }
    }
}

/// The keyboard and the emoji panel, swapped in place like the extension's
/// controller does.
final class LabKeyboardHost: UIView {
    let keyboard = KeyboardView()
    let emoji = EmojiPanelView()
    /// The keyboard's colour beside the keys, out to the screen's edges: in
    /// landscape the keyboard itself stops at the safe area.
    let shelf = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        shelf.isUserInteractionEnabled = false
        addSubview(shelf)
        addSubview(keyboard)
        addSubview(emoji)
        emoji.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = emoji.isSearching ? EmojiPanelView.searchKeysTop : 0
        keyboard.frame = CGRect(x: 0, y: top, width: bounds.width, height: bounds.height - top)
        emoji.frame = bounds
        let screen = window.map { convert($0.bounds, from: $0) } ?? bounds
        shelf.frame = CGRect(x: screen.minX, y: 0, width: screen.width, height: bounds.height)
    }

    /// Same steps as the extension controller's begin/endEmojiSearch.
    func beginSearch() {
        emoji.beginSearch()
        EmojiPanelView.arrange(keyboard: keyboard, under: emoji, searching: true)
        keyboard.isHidden = false
        setNeedsLayout()
    }

    func endSearch() {
        emoji.endSearch()
        EmojiPanelView.arrange(keyboard: keyboard, under: emoji, searching: false)
        keyboard.isHidden = true
        setNeedsLayout()
    }
}

private struct LabKeyboard: UIViewRepresentable {
    @ObservedObject var model: KeyboardLabModel
    var dark: Bool

    func makeUIView(context: Context) -> LabKeyboardHost {
        let host = LabKeyboardHost()
        let view = host.keyboard
        view.showsGlobeKey = false
        view.showsEmojiKey = true
        view.onKey = { [weak model, weak host] key in
            guard let model, let host else { return }
            if var search = model.emojiSearchInput {
                let outcome = search.handle(key.action)
                model.emojiSearchInput = search
                switch outcome {
                case .changed: Self.updateSearch(model: model, host: host)
                case .done:
                    model.emojiSearchInput = nil
                    host.endSearch()
                    host.keyboard.update(layer: model.input.layer, shift: model.input.shiftState)
                case .ignored: break
                }
                return
            }
            if key.action == .emoji {
                host.emoji.lettersTitle = model.inputMode == .latin ? "ABC" : "АБВ"
                host.emoji.isHidden = false
                host.keyboard.isHidden = true
                model.showingEmoji = true
                host.layoutIfNeeded()
                let catalog = KeyboardLabModel.emojiCatalog
                host.emoji.reload(
                    catalog: catalog,
                    recents: model.emojiRecents.shown(fallback: catalog.defaultRecents)
                )
                return
            }
            if key.action == .dictation {
                Self.toggleVoice(model: model, host: host)
                return
            }
            model.input.handle(key.action)
        }
        model.input.onVoiceInterrupted = { [weak model] in model?.voice?.cancel() }
        host.emoji.onEmoji = { [weak model] emoji in
            model?.input.insertEmoji(emoji)
            model?.emojiRecents.record(emoji)
        }
        host.emoji.onDelete = { [weak model] in
            model?.input.handle(.backspace)
        }
        host.emoji.onSearch = { [weak model, weak host] in
            guard let model, let host, model.emojiSearchInput == nil else { return }
            model.emojiSearchInput = EmojiSearchInput()
            host.beginSearch()
            Self.updateSearch(model: model, host: host)
        }
        host.emoji.onClearSearch = { [weak model, weak host] in
            guard let model, let host, model.emojiSearchInput != nil else { return }
            model.emojiSearchInput?.clear()
            Self.updateSearch(model: model, host: host)
        }
        host.emoji.onBack = { [weak model, weak host] in
            guard let model, let host else { return }
            model.emojiSearchInput = nil
            host.endSearch()
            host.emoji.isHidden = true
            host.keyboard.isHidden = false
            model.showingEmoji = false
            host.keyboard.update(layer: model.input.layer, shift: model.input.shiftState)
        }
        host.emoji.onDismiss = { [weak model, weak host] in
            host?.emoji.isHidden = true
            host?.keyboard.isHidden = false
            model?.showingEmoji = false
        }
        view.onCapsLock = { [weak model] in
            model?.input.engageCapsLock()
        }
        view.onSuggestion = { [weak model] suggestion in
            model?.input.applySuggestion(suggestion)
        }
        view.onCursorMove = { [weak model] steps in
            model?.input.moveCursor(by: steps)
        }
        view.onGesture = { [weak model] stroke in
            model?.swipes.commit(stroke) != nil
        }
        view.onGesturePreview = { [weak model, weak view] stroke in
            guard let model, let view else { return }
            model.swipes.preview(stroke)
            view.showSuggestions(model.input.suggestions)
        }
        view.onGestureAborted = { [weak model] in
            model?.input.clearGesturePreview()
        }
        view.onCorrectSwipe = { [weak model] in
            guard let input = model?.input else { return }
            if input.correctingGesture == nil {
                input.beginCorrectingGesture()
            } else {
                input.cancelCorrectingGesture()
            }
        }
        model.input.onGestureReplaced = { [weak model] word in
            model?.swipes.correct(to: word)
        }
        model.input.onGestureCorrected = { [weak model, weak view] _, meant in
            model?.swipes.correct(to: meant)
            view?.confirmSwipeLearned()
        }
        view.onSelectInputMode = { [weak model] mode in
            guard let model else { return }
            AppGroup.sharedDefaults?.set(mode.rawValue, forKey: InputSettings.Keys.inputMode)
            model.reloadSharedData() // re-reads the mode and rebuilds the engine
            model.input.onStateChange?()
        }
        model.input.onStateChange = { [weak model, weak view] in
            guard let model, let view else { return }
            model.text = model.proxy.buffer
            guard model.emojiSearchInput == nil else { return }
            view.update(layer: model.input.layer, shift: model.input.shiftState)
            view.swipeCorrection = model.input.correctingGesture != nil ? .active
                : model.input.canCorrectGesture ? .offered : .none
            let (word, compute) = model.input.suggestionComputation()
            model.suggestionScheduler.schedule(compute: compute) { [weak model, weak view] list in
                guard let model, let view, word == model.input.currentWord else { return }
                model.input.acceptComputedSuggestions(list, for: word)
                view.showSuggestions(model.input.suggestions)
            }
        }
        view.update(layer: model.input.layer, shift: model.input.shiftState)
        view.showSuggestions(model.input.suggestions)
        apply(to: host)
        return host
    }

    /// The extension controller's toggleVoice.
    static func toggleVoice(model: KeyboardLabModel, host: LabKeyboardHost) {
        if let voice = model.voice, voice.state != .idle {
            voice.stop()
            return
        }
        let voice = model.voice ?? VoiceRecognizer(host: host)
        model.voice = voice
        voice.playsHaptics = host.keyboard.playsHaptics
        voice.onStateChange = { [weak model, weak host] state in
            switch state {
            case .starting: model?.input.beginVoice()
            case .idle: model?.input.endVoice()
            case .listening, .finishing: break
            }
            host?.keyboard.voiceState = state
        }
        voice.onUpdate = { [weak model] update in
            guard let model else { return }
            model.input.typeVoice(update)
            model.text = model.proxy.buffer
        }
        voice.onFailure = { [weak host] _ in
            host?.keyboard.showNotice("Дуу таних боломжгүй байна")
        }
        voice.start()
    }

    /// Keys for the search's layer/shift; results, or recents for none.
    static func updateSearch(model: KeyboardLabModel, host: LabKeyboardHost) {
        guard let search = model.emojiSearchInput else { return }
        host.keyboard.update(layer: search.layer, shift: search.shift)
        let recents = model.emojiRecents.shown(fallback: KeyboardLabModel.emojiCatalog.defaultRecents)
        let found = model.emojiSearch.search(search.query, boost: recents)
        host.emoji.showSearch(query: search.query, results: found.isEmpty ? recents : found)
    }

    func updateUIView(_ uiView: LabKeyboardHost, context: Context) {
        apply(to: uiView)
    }

    /// KeyboardView paints its own panel background per appearance.
    private func apply(to host: LabKeyboardHost) {
        let view = host.keyboard
        view.appearance = dark ? .dark : .light
        host.emoji.appearance = view.appearance
        host.shelf.backgroundColor = KeyboardView.panelColor(dark: dark)
        view.numpadSymbols = model.fieldKind.numpadSymbols
        view.inputMode = model.inputMode
        view.showsDictationKey = model.input.settings.voiceTyping && VoiceRecognizer.isAvailable
        view.swipeTypingEnabled = model.input.settings.swipeTyping && model.inputMode == .cyrillic
            && model.emojiSearchInput == nil
    }
}

private extension FieldKind {
    var labTitle: String {
        switch self {
        case .text: "Текст"
        case .digits: "Зөвхөн тоо"
        case .decimal: "Бутархай тоо"
        case .phone: "Утасны дугаар"
        }
    }
}

#Preview {
    NavigationStack { KeyboardLabView() }
}
