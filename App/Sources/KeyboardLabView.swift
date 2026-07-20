import SwiftUI
import MonKeyboardKit

/// Hosts the real keyboard (same KeyboardView + InputController the extension
/// uses) inside the app, typing into an in-memory buffer. This is the
/// automated visual/behavioral test surface: the iOS 26 simulator cannot
/// activate third-party keyboard extensions, so UI tests drive the Lab.
@MainActor
final class KeyboardLabModel: ObservableObject {
    @Published var text = ""
    @Published var dark = false

    let proxy = BufferTextProxy()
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
        if let store = UserStore.shared() {
            let userWords = store.words().map { (word: $0, frequency: 40_000) }
            input.engine = CorrectionEngine(
                lexicon: Dictionaries.bundled(),
                userLexicon: userWords.isEmpty ? nil : MemoryLexicon(entries: userWords)
            )
            input.shortcuts = store.shortcutMap()
        }
    }
}

struct KeyboardLabView: View {
    @StateObject private var model = KeyboardLabModel()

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
                LabKeyboard(model: model)
                    .frame(
                        width: geo.size.width,
                        height: KeyboardMetrics.forWidth(geo.size.width).keyboardHeight
                    )
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .navigationTitle("Keyboard Lab")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Харагдац") { model.dark.toggle() }
                Button("Цэвэрлэх") {
                    while !model.proxy.buffer.isEmpty { model.proxy.deleteBackward() }
                    model.input.synchronize()
                    model.text = ""
                }
            }
        }
        .onAppear { model.reloadSharedData() }
    }
}

private struct LabKeyboard: UIViewRepresentable {
    @ObservedObject var model: KeyboardLabModel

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
        model.input.onStateChange = { [weak model, weak view] in
            guard let model, let view else { return }
            model.text = model.proxy.buffer
            view.update(
                layer: model.input.layer,
                shift: model.input.shiftState,
                suggestions: model.input.suggestions
            )
        }
        view.update(
            layer: model.input.layer,
            shift: model.input.shiftState,
            suggestions: model.input.suggestions
        )
        apply(to: view)
        return view
    }

    func updateUIView(_ uiView: KeyboardView, context: Context) {
        apply(to: uiView)
    }

    /// The extension gets a blurred background from the system; the Lab
    /// paints the equivalent flat color so screenshots look realistic.
    private func apply(to view: KeyboardView) {
        view.appearance = model.dark ? .dark : .light
        view.backgroundColor = model.dark
            ? UIColor(red: 0.14, green: 0.13, blue: 0.15, alpha: 1)
            : UIColor(red: 0.902, green: 0.906, blue: 0.910, alpha: 1)
    }
}

#Preview {
    NavigationStack { KeyboardLabView() }
}
