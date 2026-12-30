#if canImport(UIKit)
import UIKit

/// The full keyboard: suggestion bar + key grid.
///
/// Owns all touch handling (system-keyboard style): fingers glide between
/// keys with the callout following, two-thumb multitouch works, backspace
/// repeats, long-press yields alternates, and holding space enters
/// cursor-movement mode. Layout is computed from bounds width — landscape,
/// Split View, floating, and iPad share one path.
public final class KeyboardView: UIView, UIInputViewAudioFeedback {

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        applyPanelColor()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError() }

    public var onKey: ((Key) -> Void)?
    public var onNextKeyboard: ((UIView) -> Void)?
    public var onCapsLock: (() -> Void)?
    /// Space-bar cursor mode: called with ±character steps.
    public var onCursorMove: ((Int) -> Void)?
    /// Diagnostics: one line per touch event when the overlay is enabled.
    public var onTouchDebug: ((String) -> Void)?
    /// A completed word gesture. Fires instead of `onKey` — an armed swipe
    /// types nothing on its own. Returns whether a word was actually committed,
    /// so the commit haptic only fires when something landed.
    public var onGesture: ((GestureStroke) -> Bool)?
    /// The stroke so far, while the finger is still down, so the bar can show
    /// the word the gesture currently resolves to. Throttled.
    public var onGesturePreview: ((GestureStroke) -> Void)?
    /// An armed gesture was abandoned; drop any preview.
    public var onGestureAborted: (() -> Void)?
    public var onSuggestion: ((Suggestion) -> Void)? {
        didSet {
            suggestionBar.onTap = { [weak self] suggestion in
                guard let self else { return }
                if self.playsHaptics { self.haptics.impactOccurred(intensity: 0.8) }
                if self.playsSounds { UIDevice.current.playInputClick() }
                self.onSuggestion?(suggestion)
                self.haptics.prepare()
            }
        }
    }

    /// The button beside the suggestions: "that swipe was wrong". Pressing it
    /// takes the swiped word out so the right one can be entered; pressing it
    /// again puts the word back.
    public var onCorrectSwipe: (() -> Void)? {
        didSet {
            suggestionBar.onCorrect = { [weak self] in
                guard let self else { return }
                if self.playsHaptics { self.haptics.impactOccurred(intensity: 0.8) }
                if self.playsSounds { UIDevice.current.playInputClick() }
                self.onCorrectSwipe?()
                self.haptics.prepare()
            }
        }
    }

    public enum SwipeCorrection: Equatable, Sendable {
        case none
        /// A swiped word has just been written.
        case offered
        /// Its word is out, and the next one entered takes its place.
        case active
    }

    public var swipeCorrection: SwipeCorrection {
        get { suggestionBar.correction }
        set { suggestionBar.correction = newValue }
    }

    /// Say something in the suggestion bar's place for a few seconds.
    public func showNotice(_ text: String) {
        suggestionBar.setNotice(text, for: 3)
    }

    /// The right word was entered: a tick where the button was, and a tap.
    public func confirmSwipeLearned() {
        suggestionBar.confirmLearned()
        if playsHaptics { haptics.impactOccurred(intensity: 1.0) }
        haptics.prepare()
    }

    /// The user chose a letter layer (Cyrillic ↔ Latin) on the suggestion
    /// bar. No key — the bar is the one strip with room for a gesture: a
    /// sideways drag. From the first movement the keys and the bar's words
    /// fade out and the layout names fade in, the selection following the
    /// finger; lifting commits. A quick flick is the same gesture ended
    /// early — the fade just completes into the new layout. A stationary
    /// hold is a different gesture (remove-word prompt) and never collides.
    /// The host applies the mode (it owns settings and engine) and sets
    /// `inputMode`, which rebuilds the keys; the fades are handled here.
    public var onSelectInputMode: ((InputMode) -> Void)? {
        didSet {
            if modePan == nil {
                let pan = UIPanGestureRecognizer(target: self, action: #selector(modePanChanged(_:)))
                pan.delegate = self
                suggestionBar.addGestureRecognizer(pan)
                modePan = pan
            }
        }
    }
    private var modePan: UIPanGestureRecognizer?
    private lazy var modePicker = InputModePickerView()
    private var modePanStartX: CGFloat = 0
    /// The picker is on screen (a drag is under way).
    private var pickingMode = false
    private var pickedMode: InputMode = .cyrillic
    /// Sideways travel that moves the selection to the neighbouring layer.
    private static let pickerSelectDistance: CGFloat = 24
    /// A flick released before travelling that far still means "the other
    /// one" when it was clearly going somewhere.
    private static let flickVelocity: CGFloat = 250

    /// A finger came down on the space bar, this far above the keyboard's
    /// bottom edge (see SpaceTapLog).
    public var onSpaceTouch: ((_ aboveEdge: CGFloat) -> Void)?

    /// The user held a suggestion and confirmed removing that word from the
    /// dictionary. The prompt itself lives in the bar; this fires only on
    /// confirmation.
    public var onExcludeWord: ((Suggestion) -> Void)? {
        didSet {
            suggestionBar.onPrompt = { [weak self] in
                guard let self else { return }
                if self.playsHaptics { self.haptics.impactOccurred(intensity: 1.0) }
                self.haptics.prepare()
            }
            suggestionBar.onExclude = { [weak self] suggestion in
                guard let self else { return }
                if self.playsHaptics { self.haptics.impactOccurred(intensity: 0.8) }
                self.onExcludeWord?(suggestion)
                self.haptics.prepare()
            }
        }
    }

    public var appearance: UIKeyboardAppearance = .light {
        didSet {
            guard appearance != oldValue else { return }
            applyPanelColor()
            renderKeys()
        }
    }

    /// When true (the extension), the panel stays a ~1% veil at rest so the
    /// host's UIInputView .keyboard material shows through, gaps included, with
    /// no panel edges or top seam. The tiny alpha is deliberate: the host drops
    /// touches that land on FULLY transparent pixels, so the veil keeps every
    /// pixel forwardable while reading as transparent.
    /// When false (the Lab, which has no host material) the view paints an
    /// opaque device-measured panel instead.
    public var usesHostMaterial = false {
        didSet {
            guard usesHostMaterial != oldValue else { return }
            applyPanelColor()
        }
    }

    /// Device-measured system keyboard material color, per appearance
    /// (iPhone 15 Pro screenshots over black and white backdrops).
    private var measuredMaterial: UIColor { Self.panelColor(dark: appearance == .dark) }

    /// The panel's colour, for a screen that carries on from the keyboard.
    public static func panelColor(dark: Bool) -> UIColor {
        dark
            ? UIColor(red: 29 / 255, green: 29 / 255, blue: 29 / 255, alpha: 1)
            : UIColor(red: 226 / 255, green: 228 / 255, blue: 231 / 255, alpha: 1)
    }

    private func applyPanelColor() {
        // Extension: a ~1% veil of the measured tone lets the host .keyboard
        // material show so the body matches the un-veiled lip above (a different
        // tone — e.g. white — shifts the body lighter and seams), while staying
        // just opaque enough to keep pixels touch-forwardable (the host drops
        // touches on FULLY transparent ones; 0.011 is the floor). The Lab has no
        // host material, so it paints the full opaque panel.
        backgroundColor = usesHostMaterial
            ? measuredMaterial.withAlphaComponent(0.011)
            : measuredMaterial
    }

    /// Include a globe key in the bottom row. False on Face ID devices,
    /// where the system draws globe/mic below the keyboard.
    /// Which letter layer to draw. Changing it rebuilds the keys.
    public var inputMode: InputMode = .cyrillic {
        didSet {
            guard inputMode != oldValue, let layer = currentLayer else { return }
            rebuildKeys(for: layer)
        }
    }

    public var showsGlobeKey = true {
        didSet {
            guard showsGlobeKey != oldValue, let layer = currentLayer else { return }
            rebuildKeys(for: layer)
            renderKeys()
        }
    }

    /// Emoji search: no suggestion bar, rows from the very top at their
    /// normal height (the search field and results sit above this view).
    public var hidesSuggestionBar = false {
        didSet {
            guard hidesSuggestionBar != oldValue, let layer = currentLayer else { return }
            rebuildKeys(for: layer)
            renderKeys()
        }
    }

    /// Room above this view that top-row callouts may rise into. In emoji
    /// search the keys sit under the panel's results row, which the
    /// balloons may cover while pressed, as on iOS.
    public var calloutHeadroom: CGFloat = 0 {
        didSet { if calloutHeadroom != oldValue { setNeedsLayout() } }
    }

    /// Return drawn as the system's blue ✓ (emoji search: "done").
    public var returnKeyIsDone = false {
        didSet {
            guard returnKeyIsDone != oldValue, let layer = currentLayer else { return }
            rebuildKeys(for: layer)
            renderKeys()
        }
    }

    /// Include the emoji key left of the space bar. Off in fields that don't
    /// take emoji (see `FieldKind.acceptsEmoji`).
    public var showsEmojiKey = false {
        didSet {
            guard showsEmojiKey != oldValue, let layer = currentLayer else { return }
            rebuildKeys(for: layer)
            renderKeys()
        }
    }

    /// Include the microphone right of the space bar, in fields that also get
    /// the emoji key.
    public var showsDictationKey = false {
        didSet {
            guard showsDictationKey != oldValue, let layer = currentLayer else { return }
            rebuildKeys(for: layer)
            renderKeys()
        }
    }

    /// Voice typing: the microphone key is lit, and the bar says when to
    /// speak. What is said before the microphone is on would be lost.
    public var voiceState = VoiceRecognizer.State.idle {
        didSet {
            guard voiceState != oldValue else { return }
            let notice: String? = switch voiceState {
            case .idle, .finishing: nil
            case .starting: "Микрофон асааж байна…"
            case .listening: "Сонсож байна…"
            }
            suggestionBar.setNotice(notice)
            for view in keyViews.flatMap({ $0 }) where view.key.action == .dictation {
                view.isListening = isMicrophoneLit
                view.render(shift: currentShift, appearance: appearance)
            }
        }
    }

    private var isMicrophoneLit: Bool { voiceState == .starting || voiceState == .listening }

    /// Characters the number pad offers in the suggestion bar's place, picked
    /// by the host field's declared type (`FieldKind.numpadSymbols`). Set by
    /// the host whenever the field may have changed.
    public var numpadSymbols: [String] = [] {
        didSet {
            guard numpadSymbols != oldValue, currentLayer == .numpad else { return }
            rebuildKeys(for: .numpad)
            renderKeys()
        }
    }

    public var playsSounds = true
    /// Requires Full Access in the extension; silently no-ops without it.
    public var playsHaptics = true

    public var enableInputClicksWhenVisible: Bool { true }

    private let suggestionBar = SuggestionBarView()
    private var keyViews: [[KeyView]] = []
    /// `keyViews[0]` is the number pad's symbol strip, not a keycap row.
    private var hasSymbolStrip = false
    /// Hairlines between the strip's characters, drawn like the suggestion
    /// bar's between its slots.
    private var stripSeparators: [UIView] = []
    private var currentLayer: Layer?
    private var currentShift: ShiftState = .lowercase
    private var lastShiftTap: TimeInterval = 0
    private let haptics: UIImpactFeedbackGenerator = {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare() // keep the Taptic Engine warm from the start
        return generator
    }()

    // MARK: - Input mode gestures

    @objc private func modePanChanged(_ recognizer: UIPanGestureRecognizer) {
        let x = recognizer.location(in: self).x
        switch recognizer.state {
        case .began:
            modePanStartX = x
            pickedMode = inputMode
            openModePicker()
        case .changed:
            guard pickingMode else { return }
            select(forTravel: x - modePanStartX)
        case .ended:
            guard pickingMode else { return }
            let dx = x - modePanStartX
            let vx = recognizer.velocity(in: self).x
            // A flick that ended short of the selection distance still picks
            // the layer it was heading for.
            if pickedMode == inputMode, abs(vx) >= Self.flickVelocity {
                select(forTravel: vx > 0 ? Self.pickerSelectDistance : -Self.pickerSelectDistance)
            } else {
                select(forTravel: dx)
            }
            closeModePicker(applying: pickedMode)
        case .cancelled, .failed:
            guard pickingMode else { return }
            closeModePicker(applying: nil)
        default:
            break
        }
    }

    /// Slide right for the layer to the right, left for the left; the names
    /// sit in `InputMode.allCases` order.
    private func select(forTravel dx: CGFloat) {
        let modes = InputMode.allCases
        let current = modes.firstIndex(of: inputMode) ?? 0
        let step = dx >= Self.pickerSelectDistance ? 1 : dx <= -Self.pickerSelectDistance ? -1 : 0
        let candidate = modes[min(max(current + step, 0), modes.count - 1)]
        if candidate != pickedMode {
            pickedMode = candidate
            if playsHaptics { haptics.impactOccurred(intensity: 0.7) }
            haptics.prepare()
        }
        modePicker.select(pickedMode, animated: true)
    }

    private func openModePicker() {
        pickingMode = true
        if modePicker.superview == nil {
            addSubview(modePicker)
        }
        modePicker.frame = bounds
        modePicker.appearance = appearance
        modePicker.alpha = 0
        modePicker.select(inputMode, animated: false)
        bringSubviewToFront(modePicker)
        UIView.animate(withDuration: 0.3) {
            self.setKeysAlpha(0)
            self.suggestionBar.alpha = 0
            self.modePicker.alpha = 1
        }
    }

    private func closeModePicker(applying mode: InputMode?) {
        pickingMode = false
        if let mode, mode != inputMode {
            if playsHaptics { haptics.impactOccurred(intensity: 1.0) }
            haptics.prepare()
            onSelectInputMode?(mode)
            setKeysAlpha(0) // the rebuilt keys start invisible and fade in
        }
        UIView.animate(withDuration: 0.25, animations: {
            self.modePicker.alpha = 0
            self.setKeysAlpha(1)
            self.suggestionBar.alpha = 1
        }, completion: { _ in
            if !self.pickingMode { self.modePicker.removeFromSuperview() }
        })
    }

    private func setKeysAlpha(_ alpha: CGFloat) {
        for view in keyViews.flatMap({ $0 }) { view.alpha = alpha }
        for line in stripSeparators { line.alpha = alpha }
    }

    // MARK: - State updates

    /// Rebuild the key grid for the given state; cheap no-op if layer
    /// unchanged. Suggestions arrive separately (`showSuggestions`) because
    /// they are computed off the main thread — keys must never wait on them.
    public func update(layer: Layer, shift: ShiftState) {
        currentShift = shift
        if layer != currentLayer {
            currentLayer = layer
            rebuildKeys(for: layer)
        }
        renderKeys()
    }

    /// Refresh the suggestion bar with an asynchronously computed list.
    public func showSuggestions(_ suggestions: [Suggestion]) {
        // A gesture steering the bar paces it; see `SuggestionPacing`.
        if var pacing = suggestionPacing {
            deferredSuggestions = suggestions
            let delay = pacing.delay(forListArrivingAt: CACurrentMediaTime())
            suggestionPacing = pacing
            suggestionSettleTimer?.invalidate()
            suggestionSettleTimer = Timer.scheduledTimer(
                withTimeInterval: delay, repeats: false
            ) { [weak self] _ in
                self?.flushDeferredSuggestions()
            }
            return
        }
        suggestionBar.show(suggestions, animated: true)
    }

    private var suggestionPacing: SuggestionPacing?
    private var deferredSuggestions: [Suggestion]?
    private var suggestionSettleTimer: Timer?

    private func beginSuggestionPacing(_ pacing: SuggestionPacing) {
        suggestionPacing = pacing
    }

    /// `flush` shows the list still waiting (the caret has stopped on it);
    /// otherwise it is dropped, because the gesture's own result supersedes
    /// it. Either way the next list to arrive fades in.
    private func endSuggestionPacing(flush: Bool) {
        guard suggestionPacing != nil else { return }
        suggestionPacing = nil
        if flush {
            flushDeferredSuggestions()
        } else {
            suggestionSettleTimer?.invalidate()
            suggestionSettleTimer = nil
            deferredSuggestions = nil
        }
    }

    private func flushDeferredSuggestions() {
        suggestionSettleTimer?.invalidate()
        suggestionSettleTimer = nil
        guard let list = deferredSuggestions else {
            suggestionPacing?.reset()
            return
        }
        suggestionPacing?.reset(shownAt: CACurrentMediaTime())
        deferredSuggestions = nil
        suggestionBar.show(list, animated: true)
    }

    private func rebuildKeys(for layer: Layer) {
        endAllTouches()
        keyViews.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        if suggestionBar.superview == nil {
            addSubview(suggestionBar)
        }

        // The pad is for numbers only: word suggestions have nothing to offer
        // there, so the bar goes. The field's few useful characters take its
        // place, or with none, the pad's keys take its height.
        suggestionBar.isHidden = layer == .numpad || hidesSuggestionBar
        let layout = switch inputMode {
        case .cyrillic:
            MongolianLayout.layout(
                for: layer, withGlobe: showsGlobeKey, emoji: showsEmojiKey,
                dictation: showsDictationKey, numpadSymbols: numpadSymbols
            )
        case .latin:
            LatinLayout.layout(
                for: layer, withGlobe: showsGlobeKey, emoji: showsEmojiKey,
                dictation: showsDictationKey, numpadSymbols: numpadSymbols
            )
        }
        hasSymbolStrip = layout.hasSymbolStrip
        stripSeparators.forEach { $0.removeFromSuperview() }
        stripSeparators = hasSymbolStrip
            ? (1..<max(layout.rows[0].count, 1)).map { _ in
                let line = UIView()
                line.isUserInteractionEnabled = false
                addSubview(line)
                return line
            }
            : []
        let popups = metrics.showsKeyPopups
        keyViews = layout.rows.enumerated().map { rowIndex, row in
            row.map { key in
                let view = KeyView(key: key)
                view.lettersTitle = inputMode == .latin ? "ABC" : "АБВ"
                view.showsPopup = popups
                view.padStyle = layer == .numpad
                view.stripStyle = layout.hasSymbolStrip && rowIndex == 0
                view.doneStyle = returnKeyIsDone
                view.isListening = isMicrophoneLit && key.action == .dictation
                view.isBottomRow = rowIndex == layout.rows.count - 1
                addSubview(view)
                return view
            }
        }
        setNeedsLayout()
    }

    private func renderKeys() {
        for view in keyViews.flatMap({ $0 }) {
            view.render(shift: currentShift, appearance: appearance)
        }
        for line in stripSeparators {
            line.backgroundColor = (appearance == .dark ? UIColor.white : .black)
                .withAlphaComponent(0.12)
        }
        suggestionBar.appearance = appearance
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout() // the screen has a say in the key sizes
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !keyViews.isEmpty else { return }

        let m = metrics
        suggestionBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: m.suggestionBarHeight)
        for row in keyViews {
            for view in row { view.showsPopup = m.showsKeyPopups }
        }

        let contentWidth = bounds.width - 2 * m.horizontalInset
        let grid = hasSymbolStrip ? Array(keyViews.dropFirst()) : keyViews
        // The bottom row (space bar etc.) always fills the width; only the
        // letter/symbol rows define the shared key unit.
        let units: ([KeyView]) -> CGFloat = { $0.reduce(CGFloat(0)) { $0 + $1.key.width } }
        // The binding row is the one that needs the narrowest key unit to fit
        // (units and gaps together), so every row fits the margins. Comparing
        // unit sums alone breaks on float noise: the punctuation row's
        // 1.3 + 5 × 1.48 + 1.3 sums to 10.000000000000002, outranked the
        // 10-key digit rows, and its 6 gaps pushed the digits past the edges.
        let fitUnit: ([KeyView]) -> CGFloat = {
            (contentWidth - CGFloat($0.count - 1) * m.keyGap) / units($0)
        }
        let widest = grid.dropLast().min { fitUnit($0) < fitUnit($1) }
        let maxUnits = widest.map(units) ?? 1
        // A letter row keeps the widest row's key width, as on the system
        // keyboard: shift and delete sit at the margins and the letters stay
        // centred between them, the slack going to the two gaps beside the
        // letters (the system's wider gap around shift).
        let letterUnit = widest.map {
            (contentWidth - CGFloat($0.count - 1) * m.keyGap) / maxUnits
        } ?? 1

        // The pad's symbol strip stands in for the bar: same band, its
        // characters spread evenly across it, touch tiles meeting the first
        // row of digits.
        if hasSymbolStrip, let strip = keyViews.first {
            let tileWidth = bounds.width / CGFloat(strip.count)
            let tileHeight = m.suggestionBarHeight + 1
            for (index, view) in strip.enumerated() {
                view.frame = CGRect(
                    x: CGFloat(index) * tileWidth, y: 0, width: tileWidth, height: tileHeight
                )
                view.visualInsets = UIEdgeInsets(
                    top: 2,
                    left: index == 0 ? m.horizontalInset : m.keyGap / 2,
                    bottom: 3,
                    right: index == strip.count - 1 ? m.horizontalInset : m.keyGap / 2
                )
            }
            // Same hairline as the suggestion bar: 1 pt wide, 10 pt short of
            // the bar's pill at either end, on each boundary between tiles.
            let lineHeight = m.suggestionBarHeight - 20
            for (index, line) in stripSeparators.enumerated() {
                line.frame = CGRect(
                    x: tileWidth * CGFloat(index + 1) - 0.5,
                    y: (m.suggestionBarHeight - lineHeight) / 2,
                    width: 1,
                    height: lineHeight
                )
            }
        }

        // With neither bar nor strip (the number pad for a digits-only field)
        // the rows start near the top and share out the whole height, so the
        // keyboard keeps its size and the pad gets the tall keys of the
        // system pad.
        let barless = suggestionBar.isHidden && !hasSymbolStrip
        var y = hidesSuggestionBar ? 0 : barless ? Self.barlessTopInset : m.suggestionBarHeight + 2
        let rowHeight = barless && !hidesSuggestionBar
            ? (bounds.height - y - m.bottomInset
                - CGFloat(grid.count - 1) * m.rowGap) / CGFloat(grid.count)
            : m.rowHeight
        // Where the first row's touch tiles begin: inside the bar's lower
        // fringe, flush under the strip, or at the very top.
        let suggestionTapZone = !suggestionBar.isHidden
            ? m.suggestionBarHeight - 8
            : (hasSymbolStrip ? m.suggestionBarHeight + 1 : 0)
        for (rowIndex, row) in grid.enumerated() {
            let rowUnits = units(row)
            let gaps = CGFloat(row.count - 1) * m.keyGap
            let isBottomRow = rowIndex == grid.count - 1
            let isLetterRow = !isBottomRow && row.count > 2
            let flanked = isLetterRow
                && !Self.typesText(row.first) && !Self.typesText(row.last)
            let unitWidth = isLetterRow
                ? letterUnit
                : (contentWidth - gaps) / (isBottomRow ? rowUnits : maxUnits)
            let rowWidth = rowUnits * unitWidth + gaps
            // Flanked letter rows put their slack beside the flanking keys;
            // every other row is centred.
            let flankSlack = flanked ? max(contentWidth - rowWidth, 0) / 2 : 0
            var x = m.horizontalInset + (flanked ? 0 : (contentWidth - rowWidth) / 2)

            // Touch tiles are contiguous: each key's frame absorbs half of
            // every surrounding gap (edge keys absorb the margins) and the
            // visible keycap is inset back to its true size. Gaps therefore
            // always belong to a real element — required on device, where
            // the keyboard window drops touches that start on "nothing".
            let extendTop = rowIndex == 0 ? y - suggestionTapZone : m.rowGap / 2
            let extendBottom = isBottomRow ? bounds.height - y - rowHeight : m.rowGap / 2
            for (keyIndex, view) in row.enumerated() {
                if keyIndex == row.count - 1 { x += flankSlack }
                let w = view.key.width * unitWidth
                // The slack beside a flanking key belongs to that key's tile.
                let gapBefore = keyIndex == row.count - 1 ? m.keyGap + flankSlack : m.keyGap
                let gapAfter = keyIndex == 0 ? m.keyGap + flankSlack : m.keyGap
                let tileLeft = keyIndex == 0 ? 0 : x - gapBefore / 2
                let tileRight = keyIndex == row.count - 1 ? bounds.width : x + w + gapAfter / 2
                view.frame = CGRect(
                    x: tileLeft,
                    y: y - extendTop,
                    width: tileRight - tileLeft,
                    height: rowHeight + extendTop + extendBottom
                )
                view.visualInsets = UIEdgeInsets(
                    top: extendTop,
                    left: x - tileLeft,
                    bottom: extendBottom,
                    right: tileRight - x - w
                )
                // Custom keyboards cannot draw above their window: top-row
                // callouts compress to the available rise.
                view.calloutMaxRise = y - 2 + calloutHeadroom
                x += w + m.keyGap + (keyIndex == 0 ? flankSlack : 0)
            }
            y += rowHeight + m.rowGap
        }
    }

    private static func typesText(_ view: KeyView?) -> Bool {
        if case .input = view?.key.action { return true }
        return false
    }

    /// Top margin of a layer drawn without the suggestion bar, clear of the
    /// rounded container. Its bottom margin is the lettered layers'.
    private static let barlessTopInset: CGFloat = 8

    // MARK: - Touch orchestration

    private final class ActiveTouch {
        var view: KeyView?
        /// The key was held until its strip of other characters opened.
        var alternateEngaged = false
        /// Finger position when it did, and the option lit.
        var alternateOrigin = CGPoint.zero
        var alternateIndex = 0
        var firedOnDown = false
        var inCursorMode = false
        var glided = false
        var timer: Timer?
        let startedAt = CACurrentMediaTime()

        /// Recorded from the first letter-key touch onward, so a stroke that
        /// only *becomes* a swipe still has its opening moves.
        var path: [CGPoint] = []
        /// Seconds since touch-down, parallel to `path`. Timing is not used to
        /// decode; it is kept so a recorded stroke carries the finger's speed.
        var pathTimes: [TimeInterval] = []
        /// Set once travel passes the arming threshold; from then on the touch
        /// types nothing and resolves as a gesture on lift.
        var inSwipeMode = false

        /// Layer to fall back to when this touch raised a new one by pressing a
        /// switcher key. Set means the layer is only being held: a character
        /// picked off it springs back, a lift in place latches.
        var momentaryReturn: Layer?
        /// The press raised a new layer under the finger. Lifting without
        /// travelling only latches it: whatever key of the new layer happens
        /// to sit under the finger (the emoji key under the pad's wide АБВ)
        /// must not fire.
        var raisedLayer = false

        init(view: KeyView) {
            self.view = view
        }
    }

    private var activeTouches: [UITouch: ActiveTouch] = [:]
    private var backspaceTimer: Timer?

    /// The finger holding a switcher key down, while the layer it asked for is
    /// being built. It is the one touch a rebuild must not drop — see
    /// `endAllTouches`.
    private var momentaryTouch: UITouch?

    // MARK: Space-bar cursor mode (Gboard-style: strictly 1D)

    /// Finger travel → characters: 1:1 when slow, amplified when quick.
    private var cursorAcceleration = CursorAcceleration()
    /// Within this fraction of the keyboard's width from either edge the
    /// drag becomes a seeker: the cursor keeps stepping in that direction
    /// until the finger pulls back — how long text is crossed without
    /// re-dragging. A fraction (not a fixed point count) so the zone scales
    /// with keyboard width — iPad and landscape included.
    private static let cursorSeekFraction: CGFloat = 0.20
    /// Seek speed ramps continuously the longer the finger is held past the
    /// threshold, rather than jumping between fixed tiers: starts at
    /// `cursorSeekBaseSpeed` chars/tick and gains `cursorSeekAcceleration`
    /// chars/tick for every second held, up to `cursorSeekMaxSpeed`.
    private static let cursorSeekBaseSpeed: CGFloat = 3
    private static let cursorSeekAcceleration: CGFloat = 3
    private static let cursorSeekMaxSpeed: CGFloat = 18
    /// Last seen point and its time, plus the fractional step remainder
    /// (movement between emitted steps must accumulate or slow drags lose
    /// sub-step motion).
    private var cursorLast = CGPoint.zero
    private var cursorLastTime: TimeInterval = 0
    private var cursorCharRemainder: CGFloat = 0
    private var cursorSeekTimer: Timer?
    private var cursorSeekDirection = 0
    private var cursorActive = false

    /// ±1 inside an edge seek zone, nil in the middle of the keyboard.
    private func cursorSeekDirection(at point: CGPoint) -> Int? {
        let zone = bounds.width * Self.cursorSeekFraction
        if point.x <= zone { return -1 }
        if point.x >= bounds.width - zone { return 1 }
        return nil
    }

    private func startCursorSeek(_ direction: Int) {
        guard cursorSeekDirection != direction else { return }
        stopCursorSeek()
        cursorSeekDirection = direction
        onCursorMove?(direction) // first step lands with the finger
        let engagedAt = CACurrentMediaTime()
        cursorSeekTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let held = CACurrentMediaTime() - engagedAt
            let speed = min(
                Self.cursorSeekBaseSpeed + Self.cursorSeekAcceleration * CGFloat(held),
                Self.cursorSeekMaxSpeed
            )
            self.onCursorMove?(direction * Int(speed.rounded()))
        }
    }

    private func stopCursorSeek() {
        cursorSeekTimer?.invalidate()
        cursorSeekTimer = nil
        cursorSeekDirection = 0
    }

    private func beginCursorMode(at point: CGPoint, time: TimeInterval) {
        cursorActive = true
        cursorLast = point
        cursorLastTime = time
        cursorCharRemainder = 0
        cursorAcceleration.reset()
        beginSuggestionPacing(.cursor)
    }

    private func moveCursorFinger(to point: CGPoint, time: TimeInterval) {
        let delta = point.x - cursorLast.x
        let interval = time - cursorLastTime
        cursorLast = point
        cursorLastTime = time
        if let direction = cursorSeekDirection(at: point) {
            startCursorSeek(direction)
        } else {
            stopCursorSeek()
            cursorCharRemainder += cursorAcceleration.characters(
                forTravel: delta, over: interval
            )
            let chars = Int(cursorCharRemainder.rounded(.towardZero))
            if chars != 0 {
                cursorCharRemainder -= CGFloat(chars)
                onCursorMove?(chars)
            }
        }
    }

    private func endCursorMode() {
        stopCursorSeek()
        guard cursorActive else { return }
        cursorActive = false
        endSuggestionPacing(flush: true)
    }

    // MARK: Swipe (gesture) typing

    /// Off unless the user opts in — the decoder is new and this changes what
    /// gliding between keys means.
    public var swipeTypingEnabled = false

    /// Trail appearance, tunable from Settings while the look is being settled.
    public var swipeTrailStyle = SwipeTrailStyle() {
        didSet { swipeTrail.style = swipeTrailStyle }
    }

    /// Travel, in key widths, before a glide is treated as a word gesture.
    /// Below this a drag stays an ordinary key press with a glide, which is how
    /// the keyboard has always behaved (and how the system keyboard behaves).
    private static let swipeArmDistance: CGFloat = 1.1
    /// Drift, in key widths, that a finger holding a key still may show.
    private static let holdSlop: CGFloat = 0.35
    /// Length, in key widths, from which a swipe the system cut short is
    /// still read as a word.
    private static let cancelledSwipeDistance: CGFloat = 2.5

    private let swipeTrail = SwipeTrailView()

    /// Base-layer letter centres, keyed by character — the geometry the decoder
    /// scores against. Taken from the laid-out key views so it always matches
    /// what is on screen.
    private func letterKeyCenters() -> [Character: CGPoint] {
        var centers: [Character: CGPoint] = [:]
        for row in keyViews {
            for view in row {
                guard case .input(let text) = view.key.action,
                      let character = text.lowercased().first,
                      text.count == 1 else { continue }
                centers[character] = CGPoint(x: view.frame.midX, y: view.frame.midY)
            }
        }
        return centers
    }

    /// Attach the trail over the keys and match it to the current appearance.
    private func prepareSwipeTrail() {
        if swipeTrail.superview == nil {
            addSubview(swipeTrail)
        }
        bringSubviewToFront(swipeTrail)
        swipeTrail.frame = bounds
        swipeTrail.color = appearance == .dark ? .white : .black
    }

    private func extendSwipeTrail(to point: CGPoint) {
        prepareSwipeTrail()
        swipeTrail.append(point)
    }

    private func fadeSwipeTrail() {
        swipeTrail.finish()
    }

    /// Live preview cadence. Decoding costs ~1 ms, but rebuilding the stroke
    /// every touch event is pointless work at 120 Hz.
    private static let swipePreviewInterval: CFTimeInterval = 0.04
    private var lastSwipePreview: CFTimeInterval = 0

    /// Package the stroke so far for the decoder, in this view's coordinates.
    private func gestureStroke(_ state: ActiveTouch) -> GestureStroke {
        GestureStroke(
            points: state.path,
            timestamps: state.pathTimes,
            keyCenters: letterKeyCenters(),
            keyWidth: letterUnit,
            keyHeight: metrics.rowHeight
        )
    }

    /// True once the touch has travelled far enough to be a word gesture.
    private func shouldArmSwipe(_ state: ActiveTouch) -> Bool {
        guard swipeTypingEnabled, !state.inSwipeMode, !state.inCursorMode,
              !state.alternateEngaged, state.path.count >= 2 else { return false }
        // Another finger on the keys means typing, except one holding shift
        // for the word about to be swiped.
        guard activeTouches.values.allSatisfy({ $0 === state || $0.view?.key.action == .shift }) else {
            return false
        }
        return GestureDecoder.pathLength(state.path) > letterUnit * Self.swipeArmDistance
    }

    /// One of the twelve columns of the letter layer.
    private var letterUnit: CGFloat {
        (bounds.width - 2 * metrics.horizontalInset) / 12
    }

    private var metrics: KeyboardMetrics {
        fixedMetrics ?? .forWidth(bounds.width, on: window?.screen)
    }

    /// Sizes for a phone other than the one the tests run on.
    var fixedMetrics: KeyboardMetrics? { didSet { setNeedsLayout() } }

    /// Tiles are contiguous, so containment decides ownership — critical
    /// for wide keys: a point at the space bar's edge is *inside* the space
    /// tile even though the narrow neighbor's center is closer. Nearest-key
    /// only handles points outside every tile (safety fallback).
    private func keyView(at touch: CGPoint) -> KeyView? {
        // Rows change hands where the system's do (see `rowTouchShift`). Only
        // here: the tiles are also the swipe decoder's key centres.
        let shift = currentLayer == .numpad ? 0 : metrics.rowTouchShift
        let point = CGPoint(x: touch.x, y: touch.y - shift)
        for row in keyViews {
            for view in row where view.frame.contains(point) {
                return view
            }
        }
        var bestRow: [KeyView]?
        var bestRowDistance = CGFloat.greatestFiniteMagnitude
        for row in keyViews {
            guard let first = row.first else { continue }
            let distance = abs(point.y - first.frame.midY)
            if distance < bestRowDistance {
                bestRowDistance = distance
                bestRow = row
            }
        }
        guard let row = bestRow else { return nil }
        var best: KeyView?
        var bestDx = CGFloat.greatestFiniteMagnitude
        for view in row {
            let dx = abs(point.x - view.frame.midX)
            if dx < bestDx {
                bestDx = dx
                best = view
            }
        }
        return best
    }

    /// The next press settles the one before, as on the system keyboard. Two
    /// thumbs overlap on every fast word, and typing on the lift alone wrote
    /// their letters in the order the fingers left: "н" then space came out
    /// as " н", and a letter still held when 123 went down was lost.
    ///
    /// Only plain letters and spaces. A swipe, a held alternate, the cursor
    /// drag and a layer being held all still mean something to that finger.
    private func settleHeldKeys() {
        let held = activeTouches.filter { _, state in
            guard !state.inSwipeMode, !state.inCursorMode, !state.alternateEngaged,
                  !state.raisedLayer else { return false }
            switch state.view?.key.action {
            case .input, .space: return true
            default: return false
            }
        }
        for (touch, state) in held.sorted(by: { $0.value.startedAt < $1.value.startedAt }) {
            guard let view = state.view else { continue }
            activeTouches[touch] = nil // its lift has nothing left to do
            state.timer?.invalidate()
            view.setPressed(false)
            onKey?(view.key)
        }
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        settleHeldKeys()
        for touch in touches {
            let point = touch.location(in: self)
            // Suggestion taps are consumed by the bar's buttons; everything
            // else — including the bar's lower fringe where fast top-row
            // presses land — resolves to the nearest key, like the system.
            let resolved = keyView(at: point)
            onTouchDebug?("KB began (\(Int(point.x)),\(Int(point.y))) → \(resolved?.accessibilityLabel ?? "nil")")
            guard let view = resolved else { continue }
            if view.key.action == .space { onSpaceTouch?(bounds.height - point.y) }

            let state = ActiveTouch(view: view)
            // Only letter keys on the LETTER layer can open a word gesture: the
            // number and symbol layers have no words to decode, and dragging
            // across them must stay an ordinary glide. Space owns the cursor
            // drag, and the modifiers have their own meanings.
            if swipeTypingEnabled, currentLayer == .letters,
               case .input = view.key.action {
                state.path = [point]
                state.pathTimes = [0]
            }
            activeTouches[touch] = state
            press(view)

            switch view.key.action {
            case .backspace:
                state.firedOnDown = true
                onKey?(view.key)
                startBackspaceRepeat(for: view.key)
            case .space:
                state.timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self, weak state] _ in
                    guard let self, let state else { return }
                    state.inCursorMode = true
                    state.view?.setPressed(false)
                    self.beginCursorMode(at: touch.location(in: self), time: touch.timestamp)
                    if self.playsHaptics { self.haptics.impactOccurred() }
                    self.setCursorMode(true)
                }
            case .input where !view.key.alternates.isEmpty:
                startAlternateHold(state, touch: touch)
            case .shift where currentShift == .lowercase:
                // Engage on the PRESS so the keys show their capitals while the
                // finger travels across them — the switcher's one-off, for one
                // uppercase letter. Nothing springs it back afterwards because
                // nothing has to: `.shifted` is already a one-shot that drops to
                // lowercase after the letter it capitalises.
                //
                // Only from lowercase. With shift already on — auto-shift at a
                // sentence start, or caps lock — a press means "turn it off",
                // and that belongs on the lift, where the double tap is timed.
                state.firedOnDown = true
                onKey?(view.key)
            case .switchLayer(let target):
                // Raise the layer on the PRESS, not the lift, so the finger can
                // carry straight on to a key of the layer it just brought up and
                // lift there — the system keyboard's one-off digit. Lifting
                // without travelling latches the layer, which is all a tap ever
                // did, so the old behavior is the no-travel case of this one.
                state.firedOnDown = true
                state.raisedLayer = true
                state.momentaryReturn = currentLayer
                momentaryTouch = touch
                onKey?(view.key) // rebuilds the grid under the finger
                momentaryTouch = nil
                // The rebuild only marked itself for layout. The new keys need
                // real frames before the finger can be hit-tested against them.
                layoutIfNeeded()
                state.view = keyView(at: point)
                state.view?.setPressed(true)
                // Holding 123 in place opens the number pad. Moving off the key
                // first cancels this like any other hold, so the one-off digit
                // is untouched.
                if target == .numbers {
                    state.timer = Timer.scheduledTimer(
                        withTimeInterval: Self.numpadHoldDelay, repeats: false
                    ) { [weak self, weak state] _ in
                        // The hold matured: swap the held layer for the pad
                        // and latch it. The finger survives the rebuild like a
                        // momentary switch, resting on the pad's АБВ marked as
                        // already fired, so lifting in place (or after a
                        // jitter) types nothing, while sliding onto a digit and
                        // lifting there types that digit.
                        guard let self, let state else { return }
                        state.timer = nil
                        state.momentaryReturn = nil
                        state.firedOnDown = true
                        state.raisedLayer = true
                        state.view?.setPressed(false)
                        if self.playsHaptics { self.haptics.impactOccurred() }
                        self.momentaryTouch = touch
                        self.onKey?(Key(.switchLayer(.numpad)))
                        self.momentaryTouch = nil
                        self.layoutIfNeeded()
                        state.view = self.keyView(at: touch.location(in: self))
                        self.haptics.prepare()
                    }
                }
            default:
                break
            }
        }
    }

    // MARK: Held keys

    private static let alternateHoldDelay: TimeInterval = 0.4

    private func startAlternateHold(_ state: ActiveTouch, touch: UITouch) {
        state.timer = Timer.scheduledTimer(
            withTimeInterval: Self.alternateHoldDelay, repeats: false
        ) { [weak self, weak state] _ in
            guard let self, let state, let view = state.view else { return }
            state.timer = nil
            state.alternateEngaged = true
            state.alternateOrigin = touch.location(in: self)
            state.alternateIndex = view.key.ownAlternateIndex
            view.showAlternates(selected: state.alternateIndex)
        }
    }

    /// Slide along the strip: every option's width of travel lights the next.
    private func moveAlternate(_ state: ActiveTouch, to point: CGPoint) {
        guard let view = state.view, !view.key.alternates.isEmpty else { return }
        let steps = Int(((point.x - state.alternateOrigin.x) / view.alternatePitch).rounded())
        let index = min(max(view.key.ownAlternateIndex + steps, 0), view.key.alternates.count - 1)
        guard index != state.alternateIndex else { return }
        state.alternateIndex = index
        view.selectAlternate(index)
        if playsHaptics { haptics.impactOccurred(intensity: 0.5) }
        haptics.prepare()
    }

    /// The finger has gone where the strip does not reach: past either end,
    /// or a row and more away. On a letter that is a word swiped after a
    /// moment's rest on the first key.
    private func hasLeftAlternates(_ state: ActiveTouch, at point: CGPoint) -> Bool {
        guard swipeTypingEnabled, !state.path.isEmpty, let view = state.view else { return false }
        let steps = (point.x - state.alternateOrigin.x) / view.alternatePitch
        let own = CGFloat(view.key.ownAlternateIndex), last = CGFloat(view.key.alternates.count - 1)
        return own + steps < -1.5 || own + steps > last + 1.5
            || abs(point.y - state.alternateOrigin.y) > metrics.rowHeight * 1.2
    }

    /// What lifting the finger types.
    private func keyTyped(by state: ActiveTouch, on view: KeyView) -> Key {
        guard state.alternateEngaged, view.key.alternates.indices.contains(state.alternateIndex) else {
            return view.key
        }
        return Key(.input(view.key.alternates[state.alternateIndex]))
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let state = activeTouches[touch] else { continue }
            let point = touch.location(in: self)

            if state.inCursorMode {
                moveCursorFinger(to: point, time: touch.timestamp)
                continue
            }
            if !state.path.isEmpty {
                state.path.append(point)
                state.pathTimes.append(CACurrentMediaTime() - state.startedAt)
            }
            if state.alternateEngaged {
                guard hasLeftAlternates(state, at: point) else {
                    moveAlternate(state, to: point)
                    continue
                }
                state.alternateEngaged = false
                state.view?.setPressed(false)
            }

            if !state.path.isEmpty {
                // A finger on the move is not holding for the other letter of
                // ш or ь: a word begun slowly there would lock onto it.
                if swipeTypingEnabled, state.timer != nil, let start = state.path.first,
                   hypot(point.x - start.x, point.y - start.y) > letterUnit * Self.holdSlop {
                    state.timer?.invalidate()
                    state.timer = nil
                }
                if shouldArmSwipe(state) {
                    state.inSwipeMode = true
                    // The pending long-press alternate must not fire mid-swipe.
                    state.timer?.invalidate()
                    state.timer = nil
                    state.view?.setPressed(false)
                    if playsHaptics { haptics.impactOccurred(intensity: 0.5) }
                    onTouchDebug?("KB swipe armed")
                    beginSuggestionPacing(.swipe)
                    // Start clean (a previous trail may still be fading) and
                    // lay down the travel that armed this one, so the trail
                    // does not appear to begin mid-stroke.
                    prepareSwipeTrail()
                    swipeTrail.prime(state.path, since: state.startedAt)
                }
                if state.inSwipeMode {
                    extendSwipeTrail(to: point)
                    // Keys must not light up under a travelling swipe.
                    state.view?.setPressed(false)
                    state.view = keyView(at: point)
                    let now = CACurrentMediaTime()
                    if now - lastSwipePreview >= Self.swipePreviewInterval {
                        lastSwipePreview = now
                        onGesturePreview?(gestureStroke(state))
                    }
                    continue
                }
            }

            let newView = keyView(at: point)
            guard newView !== state.view else { continue }

            // Leaving a key cancels its pending behaviors.
            state.view?.setPressed(false)
            state.timer?.invalidate()
            state.timer = nil
            if state.view?.key.action == .backspace {
                stopBackspaceRepeat()
            }
            state.view = newView
            state.firedOnDown = false
            state.glided = true
            newView?.setPressed(true)
            if let newView, !newView.key.alternates.isEmpty { startAlternateHold(state, touch: touch) }
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            onTouchDebug?("KB ended → \(activeTouches[touch]?.view?.accessibilityLabel ?? "untracked")")
            guard let state = activeTouches.removeValue(forKey: touch) else { continue }
            state.timer?.invalidate()
            state.view?.setPressed(false)
            if state.view?.key.action == .backspace {
                stopBackspaceRepeat()
            }
            if state.inCursorMode {
                endCursorMode()
                setCursorMode(false)
            }
            // An armed swipe resolves as a word and types no key.
            if state.inSwipeMode {
                finishSwipe(state)
                continue
            }
            guard let view = state.view, !state.inCursorMode else { continue }
            if state.raisedLayer, !state.glided { continue } // a latch, see raisedLayer

            switch view.key.action {
            case .backspace:
                if !state.firedOnDown { onKey?(view.key) } // arrived by glide
            case .input:
                onKey?(keyTyped(by: state, on: view))
            case .shift:
                // Double-tap engages caps lock, like the system keyboard. The
                // second press leaves shift already on, so it never engages on
                // the way down and the tap still reads as a tap here.
                let now = CACurrentMediaTime()
                if now - lastShiftTap < 0.3 {
                    onCapsLock?()
                } else if !state.firedOnDown {
                    onKey?(view.key) // otherwise the press already engaged it
                }
                lastShiftTap = now
            case .switchLayer:
                // Already raised on the press; lifting here is what latches it.
                // Still fires when the finger only *arrived* by gliding, which
                // is a deliberate choice of that layer rather than a one-off.
                if !state.firedOnDown { onKey?(view.key) }
            case .nextKeyboard:
                onNextKeyboard?(view)
            default:
                onKey?(view.key)
            }

            // A character picked off a momentarily-raised layer is a one-off:
            // the layer springs back, so the next letter costs no second tap.
            // Only for characters — travelling to another switcher key means
            // the finger went looking for that layer and should keep it.
            if let back = state.momentaryReturn, state.glided,
               case .input = view.key.action {
                onKey?(Key(.switchLayer(back)))
            }
        }
    }

    private func finishSwipe(_ state: ActiveTouch) {
        fadeSwipeTrail()
        endSuggestionPacing(flush: false)
        let committed = onGesture?(gestureStroke(state)) ?? false
        // Confirm the word landed. Stronger than the arming tap, since this is
        // the event that actually changed the text — and with a gesture there
        // is no key-press click to stand in for it.
        if committed, playsHaptics {
            haptics.impactOccurred(intensity: 1.0)
            haptics.prepare()
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            onTouchDebug?("KB CANCELLED → \(activeTouches[touch]?.view?.accessibilityLabel ?? "untracked")")
            guard let state = activeTouches.removeValue(forKey: touch) else { continue }
            state.timer?.invalidate()
            state.view?.setPressed(false)
            if state.view?.key.action == .backspace {
                stopBackspaceRepeat()
            }
            if state.inCursorMode {
                endCursorMode()
                setCursorMode(false)
                continue
            }
            // A system recognizer can take a swipe over near the screen's edge
            // (ф and й are where back-swipes start). With most of a word drawn
            // it is still read as one; a stub is dropped, and never typed as
            // the key it stopped on, which the tap recovery below would do.
            if state.inSwipeMode {
                if GestureDecoder.pathLength(state.path) > letterUnit * Self.cancelledSwipeDistance {
                    finishSwipe(state)
                } else {
                    fadeSwipeTrail()
                    endSuggestionPacing(flush: false)
                    onGestureAborted?()
                }
                continue
            }
            // A one-off that never landed types nothing, so put the layer back
            // rather than stranding the keyboard on one the finger was only
            // passing across. An un-travelled cancel stays latched: that is a
            // tap on the switcher, and the recovery below treats it as one.
            if let back = state.momentaryReturn, state.glided {
                onKey?(Key(.switchLayer(back)))
                continue
            }
            // System recognizers sometimes cancel (rather than end) genuine
            // taps — especially in gaps and at edges. A short, un-glided
            // cancelled touch was a tap: commit it.
            guard let view = state.view,
                  !state.glided,
                  !state.firedOnDown,
                  CACurrentMediaTime() - state.startedAt < 0.35 else { continue }
            switch view.key.action {
            case .input:
                onKey?(keyTyped(by: state, on: view))
            case .space, .return, .switchLayer, .emoji, .dictation:
                onKey?(view.key)
            default:
                break
            }
        }
    }

    /// How long 123 is held before the number pad opens: UIKit's default
    /// long-press duration, the same hold the space bar uses for the cursor.
    static let numpadHoldDelay: TimeInterval = 0.5

    private func setCursorMode(_ active: Bool) {
        for view in keyViews.flatMap({ $0 }) {
            view.setGlyphsHidden(active)
        }
    }

    private func endAllTouches() {
        // A momentary switch rebuilds the grid from inside touchesBegan, and
        // that finger is the one thing that must outlive the rebuild: it is
        // still down, and the layer it just raised exists for it to travel
        // across. Every other touch belonged to the layer being torn down.
        let carried = momentaryTouch.flatMap { touch in
            activeTouches[touch].map { (touch: touch, state: $0) }
        }
        for (touch, state) in activeTouches where touch !== carried?.touch {
            state.timer?.invalidate()
            state.view?.setPressed(false)
        }
        activeTouches.removeAll()
        if let carried { activeTouches[carried.touch] = carried.state }
        stopBackspaceRepeat()
        endCursorMode()
        // A swipe dropped here would otherwise leave the bar paced for good.
        endSuggestionPacing(flush: true)
    }

    private func press(_ view: KeyView) {
        // Haptic first — before any rendering work — so the tick lands with
        // the finger, not after it. Soft intensity to match the system feel.
        if playsHaptics { haptics.impactOccurred(intensity: 0.8) }
        // The microphone key has dictation's own tone.
        if playsSounds, view.key.action != .dictation { UIDevice.current.playInputClick() }
        view.setPressed(true)
        haptics.prepare()
    }

    private func startBackspaceRepeat(for key: Key) {
        var ticks = 0
        backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.backspaceTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self else { return }
                ticks += 1
                let fires = ticks > 20 ? 3 : 1 // accelerate after ~2s
                for _ in 0..<fires { self.onKey?(key) }
            }
        }
    }

    private func stopBackspaceRepeat() {
        backspaceTimer?.invalidate()
        backspaceTimer = nil
    }
}

/// Suggestion bar matching the iOS predictive bar: taller, the literal typed
/// text on the left (quoted only when it isn't a known word), and the
/// autocorrect candidate on a full-height capsule (not bold).
final class SuggestionBarView: UIView {

    var onTap: ((Suggestion) -> Void)?
    /// The user confirmed banishing a dictionary word from suggestions.
    var onExclude: ((Suggestion) -> Void)?
    /// The confirmation prompt just appeared (host plays haptic/click).
    var onPrompt: (() -> Void)?
    /// The button for correcting the last swipe was pressed.
    var onCorrect: (() -> Void)?

    var correction: KeyboardView.SwipeCorrection = .none {
        didSet {
            guard correction != oldValue else { return }
            if correction != .none { learnedTimer?.invalidate(); learnedTimer = nil }
            UIView.animate(withDuration: 0.2, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.restyle()
                self.setNeedsLayout()
                self.layoutIfNeeded()
            }
        }
    }

    /// A message in place of the candidates: listening, or what went wrong.
    private let noticeLabel = UILabel()
    private var noticeTimer: Timer?
    private var showsNotice: Bool { noticeLabel.text != nil }

    func setNotice(_ text: String?, for duration: TimeInterval? = nil) {
        noticeTimer?.invalidate()
        noticeTimer = duration.map {
            Timer.scheduledTimer(withTimeInterval: $0, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.setNotice(nil) }
            }
        }
        if noticeLabel.superview == nil {
            noticeLabel.font = .systemFont(ofSize: 15)
            noticeLabel.textAlignment = .center
            noticeLabel.adjustsFontSizeToFitWidth = true
            noticeLabel.minimumScaleFactor = 0.7
            addSubview(noticeLabel)
            setNeedsLayout()
        }
        noticeLabel.text = text
        restyle()
    }

    private let correctButton = UIButton(type: .custom)
    private let correctIcon = UIImageView()
    private let correctPill = UIView()
    /// What to do now that the swiped word is gone.
    private let hint = UILabel()
    private static let correctWidth: CGFloat = 46
    /// Running while the tick that confirms a correction shows.
    private var learnedTimer: Timer?
    private var showsCorrect: Bool { correction != .none || learnedTimer != nil }

    func confirmLearned() {
        learnedTimer?.invalidate()
        learnedTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.learnedTimer = nil
            UIView.animate(withDuration: 0.2, delay: 0, options: [.allowUserInteraction]) {
                self.restyle()
                self.setNeedsLayout()
                self.layoutIfNeeded()
            }
        }
        restyle()
        setNeedsLayout()
    }

    @objc private func correctTapped() {
        guard correction != .none else { return }
        onCorrect?()
    }

    private func restyleCorrection(dark: Bool) {
        let learned = correction == .none && learnedTimer != nil
        let symbol = learned ? "checkmark" : correction == .active ? "xmark" : "pencil.and.scribble"
        correctIcon.image = UIImage(systemName: symbol)
        correctIcon.tintColor = (dark ? UIColor.white : .black)
            .withAlphaComponent(correctButton.isHighlighted ? 0.4 : 0.75)
        correctIcon.alpha = showsCorrect && pendingExclusion == nil ? 1 : 0
        correctButton.isEnabled = !learned
        correctButton.isHidden = !showsCorrect || pendingExclusion != nil
        correctButton.accessibilityIdentifier = "correctSwipe"
        correctButton.accessibilityLabel = learned ? "Сурлаа"
            : correction == .active ? "Засахаа болих" : "Буруу таньсан үгийг засах"
        correctPill.backgroundColor = dark ? UIColor(white: 1, alpha: 0.24) : .white
        correctPill.alpha = correction == .active && pendingExclusion == nil ? 1 : 0
        hint.textColor = (dark ? UIColor.white : .black).withAlphaComponent(0.55)
        hint.alpha = correction == .active && pendingExclusion == nil
            && suggestions.allSatisfy(\.text.isEmpty) ? 1 : 0
    }

    var appearance: UIKeyboardAppearance = .light {
        didSet { restyle() }
    }

    private(set) var suggestions: [Suggestion] = []

    /// Non-nil while the bar is asking "remove this word?" — the three slots
    /// are repurposed as [word] [remove] [cancel]. An in-bar prompt rather
    /// than a UIAlertController: presenting a modal from a keyboard extension
    /// is unreliable, and it would steal focus from the text field mid-typing.
    private var pendingExclusion: Suggestion?
    private var promptTimeout: Timer?
    private static let promptLifetime: TimeInterval = 5

    /// Tap targets span the full bar column; the visual pill and label are
    /// separate so the pill can be pill-sized while presses stay easy.
    private let buttons: [UIButton] = (0..<3).map { _ in UIButton(type: .custom) }

    private let pills: [UIView] = (0..<3).map { _ in
        let view = UIView()
        view.layer.cornerCurve = .continuous
        view.isUserInteractionEnabled = false
        return view
    }

    /// Each slot's word changes letter by letter (see `MorphingLabel`).
    private let labels: [MorphingLabel] = (0..<3).map { _ in
        let label = MorphingLabel()
        label.font = .systemFont(ofSize: 18)
        label.minimumScaleFactor = 0.6
        return label
    }

    private let separators: [UIView] = (0..<2).map { _ in UIView() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        separators.forEach(addSubview)
        pills.forEach(addSubview)
        labels.forEach(addSubview)
        buttons.enumerated().forEach { index, button in
            button.tag = index
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            button.addTarget(self, action: #selector(pressChanged), for: [
                .touchDown, .touchUpInside, .touchUpOutside, .touchCancel, .touchDragEnter, .touchDragExit,
            ])
            let hold = UILongPressGestureRecognizer(
                target: self, action: #selector(longPressed(_:))
            )
            hold.minimumPressDuration = 0.5
            button.addGestureRecognizer(hold)
            addSubview(button)
        }
        hint.text = "Зөв үгээ бичээрэй"
        hint.font = .systemFont(ofSize: 16)
        hint.textAlignment = .center
        hint.adjustsFontSizeToFitWidth = true
        hint.alpha = 0
        correctPill.isUserInteractionEnabled = false
        correctPill.layer.cornerCurve = .continuous
        correctPill.alpha = 0
        correctIcon.contentMode = .center
        correctIcon.preferredSymbolConfiguration = .init(pointSize: 17, weight: .medium)
        correctIcon.alpha = 0
        correctButton.isHidden = true
        correctButton.addTarget(self, action: #selector(correctTapped), for: .touchUpInside)
        correctButton.addTarget(self, action: #selector(pressChanged), for: [
            .touchDown, .touchUpInside, .touchUpOutside, .touchCancel, .touchDragEnter, .touchDragExit,
        ])
        [hint, correctPill, correctIcon, correctButton].forEach(addSubview)
    }

    /// Holding any slot showing a *dictionary* word offers to remove it —
    /// including the literal slot, which is where a bad dictionary entry
    /// actually shows up (see `Suggestion.isRemovable`). Only an unknown typed
    /// word is exempt: there is nothing to remove.
    @objc private func longPressed(_ sender: UILongPressGestureRecognizer) {
        guard sender.state == .began, pendingExclusion == nil,
              let index = sender.view?.tag, index < suggestions.count else { return }
        let suggestion = suggestions[index]
        guard suggestion.isRemovable else { return }
        pendingExclusion = suggestion
        promptTimeout?.invalidate()
        promptTimeout = Timer.scheduledTimer(
            withTimeInterval: Self.promptLifetime, repeats: false
        ) { [weak self] _ in
            self?.cancelPrompt()
        }
        onPrompt?()
        restyle()
        setNeedsLayout()
    }

    /// Drop the remove-word prompt (the held finger went on to do something
    /// else, e.g. slide into the layout picker).
    func dismissPrompt() { cancelPrompt() }

    private func cancelPrompt() {
        promptTimeout?.invalidate()
        promptTimeout = nil
        guard pendingExclusion != nil else { return }
        pendingExclusion = nil
        restyle()
        setNeedsLayout()
    }

    /// Any pressed suggestion lights up with the pill, like the system bar.
    /// Restyle async so isHighlighted has settled (else the pill lingers).
    @objc private func pressChanged() {
        DispatchQueue.main.async { [weak self] in self?.restyle() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // No deinit cleanup: the timeout is one-shot and captures self weakly, so
    // it fires harmlessly at most once after the bar goes away. (A nonisolated
    // deinit cannot touch the non-Sendable Timer under Swift 6 anyway.)

    /// `animated` morphs each slot's word into its new one and fades the
    /// capsule; the system bar animates every change this way.
    func show(_ suggestions: [Suggestion], animated: Bool = false) {
        self.suggestions = suggestions
        // Typing on dismisses a pending prompt — the candidate it referred to
        // is already gone.
        promptTimeout?.invalidate()
        promptTimeout = nil
        if pendingExclusion != nil { setNeedsLayout() }
        pendingExclusion = nil
        restyle(animated: animated)
    }

    private func setPill(_ index: Int, visible: Bool, animated: Bool) {
        let alpha: CGFloat = visible ? 1 : 0
        guard pills[index].alpha != alpha else { return }
        if animated {
            UIView.animate(withDuration: MorphingLabel.fadeInDuration, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.pills[index].alpha = alpha
            }
        } else {
            pills[index].alpha = alpha
        }
    }

    /// `[“word”] [Хасах] [Болих]` in place of the candidates.
    private func restyleExclusionPrompt(_ pending: Suggestion, dark: Bool) {
        let titles = ["\u{201C}\(pending.text)\u{201D}", "Хасах", "Болих"]
        let pillColor = dark ? UIColor(white: 1, alpha: 0.24) : UIColor.white
        for index in 0..<3 {
            labels[index].setText(titles[index], animated: false)
            labels[index].textColor = index == 1
                ? .systemRed
                : (dark ? .white : .black)
            setPill(index, visible: index != 0, animated: false)
            pills[index].backgroundColor = pillColor
            buttons[index].isEnabled = true
            buttons[index].accessibilityLabel = titles[index]
        }
        separators.forEach { $0.isHidden = true }
    }

    private func restyle(animated: Bool = false) {
        let dark = appearance == .dark
        let textColor: UIColor = dark ? .white : .black
        restyleCorrection(dark: dark)
        if let pending = pendingExclusion {
            restyleExclusionPrompt(pending, dark: dark)
            return
        }
        noticeLabel.textColor = textColor.withAlphaComponent(0.55)
        if showsNotice {
            for index in 0..<3 {
                labels[index].setText("", animated: false)
                setPill(index, visible: false, animated: false)
                buttons[index].isEnabled = false
                buttons[index].accessibilityLabel = nil
            }
            separators.forEach { $0.isHidden = true }
            return
        }
        for index in 0..<3 {
            let suggestion = index < suggestions.count ? suggestions[index] : nil
            var title = suggestion?.text ?? ""
            if suggestion?.isQuoted == true {
                title = "\u{201C}\(title)\u{201D}"
            }
            labels[index].setText(title, animated: animated)
            labels[index].textColor = textColor
            // The would-be-applied candidate sits on a capsule, like iOS —
            // and any candidate lights up with the pill while pressed.
            let pillColor = dark ? UIColor(white: 1, alpha: 0.24) : UIColor.white
            if buttons[index].isHighlighted, suggestion != nil {
                pills[index].backgroundColor = dark
                    ? UIColor(white: 1, alpha: 0.32)
                    : UIColor(white: 1, alpha: 0.85)
                setPill(index, visible: true, animated: false)
            } else {
                setPill(index, visible: suggestion?.isAutocorrect == true, animated: animated)
                pills[index].backgroundColor = pillColor
            }
            // A blank slot is a spacer, not a target: gesture previews put the
            // live word in the middle column and pad the sides when there are
            // fewer than three candidates.
            buttons[index].isEnabled = !(suggestion?.text.isEmpty ?? true)
            buttons[index].accessibilityLabel = suggestion?.text
        }
        for (index, separator) in separators.enumerated() {
            separator.backgroundColor = (dark ? UIColor.white : .black)
                .withAlphaComponent(0.12)
            let capsuleAdjacent = suggestions.indices.contains(index)
                && (suggestions[index].isAutocorrect
                    || (suggestions.indices.contains(index + 1) && suggestions[index + 1].isAutocorrect))
            separator.isHidden = suggestions.count <= index + 1 || capsuleAdjacent
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        if let pending = pendingExclusion {
            let confirmed = sender.tag == 1
            cancelPrompt()
            if confirmed { onExclude?(pending) }
            return
        }
        guard sender.tag < suggestions.count else { return }
        onTap?(suggestions[sender.tag])
    }

    /// Anything that isn't an active suggestion button passes through to
    /// the keyboard's key handling underneath.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view === self ? nil : view
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The prompt that asks about removing a word takes the whole bar.
        let side = showsCorrect && pendingExclusion == nil ? Self.correctWidth : 0
        let slot = (bounds.width - side) / 3
        // Fill most of the bar: bigger pill + smaller top margin. On Liquid
        // Glass the host pads above our whole view, so a tall centered pill
        // keeps that top gap from dominating; compatibility hosts just see a
        // fuller bar.
        let pillHeight = bounds.height - 10
        let pillY = (bounds.height - pillHeight) / 2
        for index in 0..<3 {
            // Suggestions own the bar down to the top key row's touch fringe
            // (fast typing lands high); the bottom 8pt is left to that row,
            // matching the extendTop the key grid reserves above row 0.
            buttons[index].frame = CGRect(
                x: CGFloat(index) * slot, y: 0, width: slot, height: bounds.height - 8
            )
            pills[index].frame = CGRect(
                x: CGFloat(index) * slot + 4, y: pillY, width: slot - 8, height: pillHeight
            )
            pills[index].layer.cornerRadius = pillHeight / 2
            labels[index].frame = pills[index].frame
        }
        for (index, separator) in separators.enumerated() {
            separator.frame = CGRect(
                x: slot * CGFloat(index + 1) - 0.5,
                y: pillY + 5,
                width: 1,
                height: pillHeight - 10
            )
        }
        correctButton.frame = CGRect(x: bounds.width - Self.correctWidth, y: 0,
                                     width: Self.correctWidth, height: bounds.height - 8)
        let pillSide = min(pillHeight, Self.correctWidth - 6)
        correctPill.frame = CGRect(x: correctButton.frame.midX - pillSide / 2, y: (bounds.height - pillSide) / 2,
                                   width: pillSide, height: pillSide)
        correctPill.layer.cornerRadius = pillSide / 2
        correctIcon.frame = correctPill.frame
        noticeLabel.frame = bounds.insetBy(dx: 12, dy: 0)
        hint.frame = CGRect(x: 12, y: 0, width: max(bounds.width - side - 16, 0), height: bounds.height)
    }
}


/// Full-keyboard overlay while a held finger slides between letter layers:
/// the layout names side by side, the one under selection on a pill.
final class InputModePickerView: UIView {

    var appearance: UIKeyboardAppearance = .light {
        didSet { restyle() }
    }

    /// The layout names, small, under the codes.
    private let labels: [UILabel] = InputMode.allCases.map { mode in
        let label = UILabel()
        label.text = mode.displayName
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textAlignment = .center
        return label
    }
    /// MN / EN — the mark people recognise without reading.
    private let codes: [UILabel] = InputMode.allCases.map { mode in
        let label = UILabel()
        label.attributedText = NSAttributedString(string: mode.shortCode, attributes: [
            .font: UIFont.systemFont(ofSize: 44, weight: .bold),
            .kern: 2,
        ])
        label.textAlignment = .center
        return label
    }
    private let pill = UIView()
    private var selected: InputMode = .cyrillic

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false // the bar's gesture keeps driving
        pill.layer.cornerCurve = .continuous
        addSubview(pill)
        labels.forEach(addSubview)
        codes.forEach(addSubview)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func select(_ mode: InputMode, animated: Bool) {
        selected = mode
        guard animated else { layoutPill(); restyle(); return }
        UIView.animate(withDuration: 0.15) {
            self.layoutPill()
            self.restyle()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let count = CGFloat(labels.count)
        let slotWidth = bounds.width / count
        let centerY = bounds.midY
        for (index, label) in labels.enumerated() {
            codes[index].frame = CGRect(x: slotWidth * CGFloat(index), y: centerY - 40, width: slotWidth, height: 52)
            label.frame = CGRect(x: slotWidth * CGFloat(index), y: centerY + 12, width: slotWidth, height: 20)
        }
        layoutPill()
    }

    private func layoutPill() {
        guard let index = InputMode.allCases.firstIndex(of: selected) else { return }
        let label = labels[index]
        let width = max(codes[index].intrinsicContentSize.width, label.intrinsicContentSize.width) + 64
        // Wraps the code and the name together.
        pill.frame = CGRect(x: label.frame.midX - width / 2, y: codes[index].frame.minY - 8,
                            width: width, height: label.frame.maxY - codes[index].frame.minY + 18)
        pill.layer.cornerRadius = 26
    }

    private func restyle() {
        let dark = appearance == .dark
        pill.backgroundColor = dark ? UIColor(white: 1, alpha: 0.24) : .white
        for (index, label) in labels.enumerated() {
            let isSelected = InputMode.allCases[index] == selected
            codes[index].textColor = (dark ? UIColor.white : .black).withAlphaComponent(isSelected ? 1 : 0.4)
            label.textColor = (dark ? UIColor.white : .black).withAlphaComponent(isSelected ? 0.75 : 0.35)
        }
    }
}


extension KeyboardView: UIGestureRecognizerDelegate {
    /// The layer picker's drag must be sideways; anything steeper is not it.
    public override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === modePan, let pan = recognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(recognizer)
        }
        let v = pan.velocity(in: self)
        return abs(v.x) > abs(v.y) * 1.5
    }
}
#endif
