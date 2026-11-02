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
        }
    }
    /// Mirrors the setting so the Lab keyboard draws the chosen layer.
    @Published var inputMode: InputMode = .cyrillic
}

struct KeyboardLabView: View {
    @StateObject private var model = KeyboardLabModel()
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { model.manualDark ?? (colorScheme == .dark) }

    var body: some View {
        VStack(spacing: 12) {
            Text(model.text.isEmpty ? "…" : model.text)
                .font(.title3)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("labOutput")
                .padding(.horizontal)
                .padding(.top, 8)

            Spacer()

            GeometryReader { geo in
                LabKeyboard(model: model, dark: isDark)
                    .frame(
                        width: geo.size.width,
                        height: KeyboardMetrics.forWidth(geo.size.width).keyboardHeight
                    )
                    .frame(maxHeight: .infinity, alignment: .bottom)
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
        .background(ContentSwipeBackDisabled())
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

private struct LabKeyboard: UIViewRepresentable {
    @ObservedObject var model: KeyboardLabModel
    var dark: Bool

    func makeUIView(context: Context) -> KeyboardView {
        let view = KeyboardView()
        view.showsGlobeKey = false
        view.onKey = { [weak model] key in
            model?.input.handle(key.action)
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
        view.onSelectInputMode = { [weak model] mode in
            guard let model else { return }
            AppGroup.sharedDefaults?.set(mode.rawValue, forKey: InputSettings.Keys.inputMode)
            model.reloadSharedData() // re-reads the mode and rebuilds the engine
            model.input.onStateChange?()
        }
        model.input.onStateChange = { [weak model, weak view] in
            guard let model, let view else { return }
            model.text = model.proxy.buffer
            view.update(layer: model.input.layer, shift: model.input.shiftState)
            let (word, compute) = model.input.suggestionComputation()
            model.suggestionScheduler.schedule(compute: compute) { [weak model, weak view] list in
                guard let model, let view, word == model.input.currentWord else { return }
                model.input.acceptComputedSuggestions(list, for: word)
                view.showSuggestions(model.input.suggestions)
            }
        }
        view.update(layer: model.input.layer, shift: model.input.shiftState)
        view.showSuggestions(model.input.suggestions)
        apply(to: view)
        return view
    }

    func updateUIView(_ uiView: KeyboardView, context: Context) {
        apply(to: uiView)
    }

    /// KeyboardView paints its own panel background per appearance.
    private func apply(to view: KeyboardView) {
        view.appearance = dark ? .dark : .light
        view.numpadSymbols = model.fieldKind.numpadSymbols
        view.inputMode = model.inputMode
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
