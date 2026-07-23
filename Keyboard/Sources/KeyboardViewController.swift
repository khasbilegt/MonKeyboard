import UIKit
import MonKeyboardKit

/// Principal class of the keyboard extension. Thin glue: all input behavior
/// lives in `InputController` (testable), all rendering in `KeyboardView`.
final class KeyboardViewController: UIInputViewController {

    private var keyboardView: KeyboardView!
    private var input: InputController!
    private var heightConstraint: NSLayoutConstraint?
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
    private let geometryLabel = UILabel()
    private var debugLines: [String] = []

    private func appendDebug(_ line: String) {
        guard !debugLabel.isHidden else { return }
        debugLines.append(line)
        if debugLines.count > 6 { debugLines.removeFirst(debugLines.count - 6) }
        debugLabel.text = debugLines.joined(separator: "\n")
    }

    private func configureDebugOverlay(enabled: Bool) {
        if debugLabel.superview == nil {
            for (label, color) in [(geometryLabel, UIColor.green), (debugLabel, UIColor.yellow)] {
                label.numberOfLines = 0
                label.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
                label.textColor = color
                label.backgroundColor = UIColor.black.withAlphaComponent(0.55)
                label.isUserInteractionEnabled = false
                label.layer.zPosition = 1000
                label.translatesAutoresizingMaskIntoConstraints = false
                view.addSubview(label)
            }
            // geometry probe pins to the safe area so the container lip can't
            // hide it; the touch log stacks beneath.
            NSLayoutConstraint.activate([
                geometryLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
                geometryLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                geometryLabel.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.62),
                debugLabel.topAnchor.constraint(equalTo: geometryLabel.bottomAnchor),
                debugLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                debugLabel.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.62),
            ])
        }
        geometryLabel.isHidden = !enabled
        debugLabel.isHidden = !enabled
        keyboardView.onTouchDebug = enabled ? { [weak self] line in self?.appendDebug(line) } : nil
        (view as? DiagnosticInputView)?.debugEnabled = enabled
        logGeometry()
    }

    /// TEMPORARY probe: dumps the geometry that decides how we fix the
    /// suggestion bar on iOS 26's Liquid Glass keyboard container. On a
    /// Liquid Glass host iOS insets our content inside a rounded container;
    /// on a compatibility host it doesn't. We need to know whether that inset
    /// reaches us as `safeAreaInsets`, as a superview/window offset, or not at
    /// all — read this in Messages (Liquid Glass) vs. a compatibility app.
    /// Remove once the layout fix lands.
    private func logGeometry() {
        guard geometryLabel.superview != nil, !geometryLabel.isHidden else { return }
        let b = view.bounds
        let sa = view.safeAreaInsets
        let win = view.window
        let winSA = win?.safeAreaInsets ?? .zero
        let sv = view.superview?.bounds ?? .zero
        func n(_ v: CGFloat) -> String { String(format: "%.0f", v) }
        var lines = [
            "bounds \(n(b.width))x\(n(b.height))",
            "safeArea t\(n(sa.top)) b\(n(sa.bottom)) l\(n(sa.left)) r\(n(sa.right))",
            "winSafe t\(n(winSA.top)) b\(n(winSA.bottom))",
            "super \(n(sv.width))x\(n(sv.height)) winH \(n(win?.bounds.height ?? 0))",
        ]
        if let win { lines.append("inWin y\(n(view.convert(b, to: win).minY))") }
        geometryLabel.text = lines.joined(separator: "\n")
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
        NSLayoutConstraint.activate([
            keyboardView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboardView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboardView.topAnchor.constraint(equalTo: view.topAnchor),
            keyboardView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        keyboardView.onKey = { [weak self] key in
            self?.input.handle(key.action)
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
        keyboardView.onCursorMove = { [weak self] steps in
            self?.input.moveCursor(by: steps)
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

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        logGeometry()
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
        reloadSharedData()
        input.synchronize()
    }

    /// Pull settings, personal words, and shortcuts from the App Group.
    /// Without Full Access the store is unreachable and the keyboard simply
    /// runs on the bundled dictionary.
    private func reloadSharedData() {
        input.settings = InputSettings.load(from: AppGroup.sharedDefaults)
        keyboardView.playsSounds = input.settings.keySounds
        keyboardView.playsHaptics = input.settings.keyHaptics
        configureDebugOverlay(enabled: input.settings.debugOverlay)
        if let store = UserStore.shared() {
            let userWords = store.words().map { (word: $0, frequency: 40_000) }
            input.engine = CorrectionEngine(
                lexicon: Dictionaries.bundled(),
                userLexicon: userWords.isEmpty ? nil : MemoryLexicon(entries: userWords)
            )
            input.shortcuts = store.shortcutMap()
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        updateHeight(forWidth: size.width)
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        syncAppearance()
        neuterSystemGestureInterference()
        input.synchronize()
    }

    /// Assign only on change: KeyboardView re-renders every key on
    /// appearance change, and syncAppearance runs on every layout pass.
    private func syncAppearance() {
        let resolved = resolvedAppearance()
        if keyboardView.appearance != resolved {
            keyboardView.appearance = resolved
        }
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
        keyboardView.update(
            layer: input.layer,
            shift: input.shiftState,
            suggestions: input.suggestions
        )
    }

    private func updateHeight(forWidth width: CGFloat? = nil) {
        let metrics = KeyboardMetrics.forWidth(width ?? view.bounds.width)
        if let heightConstraint {
            heightConstraint.constant = metrics.keyboardHeight
        } else {
            let constraint = view.heightAnchor.constraint(equalToConstant: metrics.keyboardHeight)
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
