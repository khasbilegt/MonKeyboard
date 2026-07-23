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

    /// System-material backing for the extension (see applyPanelColor). Renders
    /// the same frosted glass the host's keyboard material does: it frosts the
    /// content behind us rather than leaking it, so a switch-transition instant
    /// shows frosted glass — not raw app content like the near-clear veil did —
    /// while matching the iOS lip's material (no top seam). Non-interactive so
    /// KeyboardView keeps every touch; it sits at the back, behind the keys.
    private let materialView: UIVisualEffectView = {
        let v = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        v.isUserInteractionEnabled = false
        return v
    }()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        insertSubview(materialView, at: 0)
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

    public var appearance: UIKeyboardAppearance = .light {
        didSet {
            guard appearance != oldValue else { return }
            applyPanelColor()
            renderKeys()
        }
    }

    /// When true (the extension), the panel stays a ~1% veil so the host's
    /// UIInputView `.keyboard` material — the authentic system glass — shows
    /// through, gaps included, and matches the rounded container with no
    /// visible panel edges or top seam. The tiny alpha is deliberate: the
    /// host drops touches that land on FULLY transparent pixels, so a veil
    /// keeps every pixel forwardable while reading as transparent.
    /// When false (the Lab, which has no system material behind it) the view
    /// paints an opaque device-measured panel instead.
    public var usesHostMaterial = false {
        didSet {
            guard usesHostMaterial != oldValue else { return }
            applyPanelColor()
        }
    }

    /// Device-measured system keyboard material color, per appearance
    /// (dark 2026-07; light calibrated 2026-07-23 from black/white-backdrop
    /// screenshots of the owner's iPhone 15 Pro).
    private var measuredMaterial: UIColor {
        appearance == .dark
            ? UIColor(red: 29 / 255, green: 29 / 255, blue: 29 / 255, alpha: 1)
            : UIColor(red: 226 / 255, green: 228 / 255, blue: 231 / 255, alpha: 1)
    }

    private func applyPanelColor() {
        // Extension: a real system-material view backs the keyboard — it frosts
        // whatever is behind us (no raw bleed) and renders the same glass as the
        // iOS lip (no top seam), and its frosted (non-transparent) pixels keep
        // every gap touch-forwardable. Force it to the KEYBOARD appearance (the
        // material otherwise follows the system trait, which can differ). The
        // Lab has no host content behind it, so it uses the opaque panel.
        materialView.isHidden = !usesHostMaterial
        materialView.overrideUserInterfaceStyle = appearance == .dark ? .dark : .light
        backgroundColor = usesHostMaterial ? .clear : measuredMaterial
    }

    /// Include a globe key in the bottom row. False on Face ID devices,
    /// where the system draws globe/mic below the keyboard.
    public var showsGlobeKey = true {
        didSet {
            guard showsGlobeKey != oldValue, let layer = currentLayer else { return }
            rebuildKeys(for: layer)
            renderKeys()
        }
    }

    public var playsSounds = true
    /// Requires Full Access in the extension; silently no-ops without it.
    public var playsHaptics = true

    public var enableInputClicksWhenVisible: Bool { true }

    private let suggestionBar = SuggestionBarView()
    private var keyViews: [[KeyView]] = []
    private var currentLayer: Layer?
    private var currentShift: ShiftState = .lowercase
    private var lastShiftTap: TimeInterval = 0
    private let haptics: UIImpactFeedbackGenerator = {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare() // keep the Taptic Engine warm from the start
        return generator
    }()

    // MARK: - State updates

    /// Rebuild the key grid for the given state; cheap no-op if layer unchanged.
    public func update(layer: Layer, shift: ShiftState, suggestions: [Suggestion]) {
        suggestionBar.show(suggestions)
        currentShift = shift
        if layer != currentLayer {
            currentLayer = layer
            rebuildKeys(for: layer)
        }
        renderKeys()
    }

    private func rebuildKeys(for layer: Layer) {
        endAllTouches()
        keyViews.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        if suggestionBar.superview == nil {
            addSubview(suggestionBar)
        }

        let layout = MongolianLayout.layout(for: layer, withGlobe: showsGlobeKey)
        let popups = KeyboardMetrics.forWidth(bounds.width).showsKeyPopups
        keyViews = layout.rows.map { row in
            row.map { key in
                let view = KeyView(key: key)
                view.showsPopup = popups
                view.forceSpecialColor = layer != .letters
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
        suggestionBar.appearance = appearance
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        materialView.frame = bounds
        sendSubviewToBack(materialView)
        guard !keyViews.isEmpty else { return }

        let m = KeyboardMetrics.forWidth(bounds.width)
        suggestionBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: m.suggestionBarHeight)
        for row in keyViews {
            for view in row { view.showsPopup = m.showsKeyPopups }
        }

        let contentWidth = bounds.width - 2 * m.horizontalInset
        // The bottom row (space bar etc.) always fills the width; only the
        // letter/symbol rows define the shared key unit.
        let maxUnits = keyViews.dropLast()
            .map { row in row.reduce(CGFloat(0)) { $0 + $1.key.width } }
            .max() ?? 1

        var y = m.suggestionBarHeight + 2
        let suggestionTapZone = m.suggestionBarHeight - 8
        for (rowIndex, row) in keyViews.enumerated() {
            let units = row.reduce(CGFloat(0)) { $0 + $1.key.width }
            let gaps = CGFloat(row.count - 1) * m.keyGap
            let isBottomRow = rowIndex == keyViews.count - 1
            let unitWidth = (contentWidth - gaps) / (isBottomRow ? units : maxUnits)
            let rowWidth = units * unitWidth + gaps
            var x = m.horizontalInset + (contentWidth - rowWidth) / 2

            // Touch tiles are contiguous: each key's frame absorbs half of
            // every surrounding gap (edge keys absorb the margins) and the
            // visible keycap is inset back to its true size. Gaps therefore
            // always belong to a real element — required on device, where
            // the keyboard window drops touches that start on "nothing".
            let extendTop = rowIndex == 0 ? y - suggestionTapZone : m.rowGap / 2
            let extendBottom = isBottomRow ? bounds.height - y - m.rowHeight : m.rowGap / 2
            for (keyIndex, view) in row.enumerated() {
                let w = view.key.width * unitWidth
                let tileLeft = keyIndex == 0 ? 0 : x - m.keyGap / 2
                let tileRight = keyIndex == row.count - 1 ? bounds.width : x + w + m.keyGap / 2
                view.frame = CGRect(
                    x: tileLeft,
                    y: y - extendTop,
                    width: tileRight - tileLeft,
                    height: m.rowHeight + extendTop + extendBottom
                )
                view.visualInsets = UIEdgeInsets(
                    top: extendTop,
                    left: x - tileLeft,
                    bottom: extendBottom,
                    right: tileRight - x - w
                )
                // Custom keyboards cannot draw above their window: top-row
                // callouts compress to the available rise.
                view.calloutMaxRise = y - 2
                x += w + m.keyGap
            }
            y += m.rowHeight + m.rowGap
        }
    }

    // MARK: - Touch orchestration

    private final class ActiveTouch {
        var view: KeyView?
        var alternateEngaged = false
        var firedOnDown = false
        var inCursorMode = false
        var glided = false
        var timer: Timer?
        let startedAt = CACurrentMediaTime()

        init(view: KeyView) {
            self.view = view
        }
    }

    private var activeTouches: [UITouch: ActiveTouch] = [:]
    private var backspaceTimer: Timer?
    private var cursorLastX: CGFloat = 0

    /// Tiles are contiguous, so containment decides ownership — critical
    /// for wide keys: a point at the space bar's edge is *inside* the space
    /// tile even though the narrow neighbor's center is closer. Nearest-key
    /// only handles points outside every tile (safety fallback).
    private func keyView(at point: CGPoint) -> KeyView? {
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

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let point = touch.location(in: self)
            // Suggestion taps are consumed by the bar's buttons; everything
            // else — including the bar's lower fringe where fast top-row
            // presses land — resolves to the nearest key, like the system.
            let resolved = keyView(at: point)
            onTouchDebug?("KB began (\(Int(point.x)),\(Int(point.y))) → \(resolved?.accessibilityLabel ?? "nil")")
            guard let view = resolved else { continue }

            let state = ActiveTouch(view: view)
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
                    self.cursorLastX = touch.location(in: self).x
                    if self.playsHaptics { self.haptics.impactOccurred() }
                    self.setCursorMode(true)
                }
            case .input where !view.key.alternates.isEmpty:
                state.timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak state] _ in
                    guard let state else { return }
                    state.alternateEngaged = true
                    state.view?.showAlternateInCallout()
                }
            default:
                break
            }
        }
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let state = activeTouches[touch] else { continue }
            let point = touch.location(in: self)

            if state.inCursorMode {
                let steps = Int((point.x - cursorLastX) / 9)
                if steps != 0 {
                    cursorLastX += CGFloat(steps) * 9
                    onCursorMove?(steps)
                }
                continue
            }
            // Long-press alternate locks onto its key.
            if state.alternateEngaged { continue }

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
            if state.inCursorMode { setCursorMode(false) }
            guard let view = state.view, !state.inCursorMode else { continue }

            switch view.key.action {
            case .backspace:
                if !state.firedOnDown { onKey?(view.key) } // arrived by glide
            case .input:
                if state.alternateEngaged, let alternate = view.key.alternates.first {
                    onKey?(Key(.input(alternate)))
                } else {
                    onKey?(view.key)
                }
            case .shift:
                // Double-tap engages caps lock, like the system keyboard.
                let now = CACurrentMediaTime()
                if now - lastShiftTap < 0.3 {
                    onCapsLock?()
                } else {
                    onKey?(view.key)
                }
                lastShiftTap = now
            case .nextKeyboard:
                onNextKeyboard?(view)
            default:
                onKey?(view.key)
            }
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
                setCursorMode(false)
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
                onKey?(state.alternateEngaged
                    ? Key(.input(view.key.alternates.first ?? ""))
                    : view.key)
            case .space, .return, .switchLayer:
                onKey?(view.key)
            default:
                break
            }
        }
    }

    private func setCursorMode(_ active: Bool) {
        for view in keyViews.flatMap({ $0 }) {
            view.setGlyphsHidden(active)
        }
    }

    private func endAllTouches() {
        for state in activeTouches.values {
            state.timer?.invalidate()
            state.view?.setPressed(false)
        }
        activeTouches.removeAll()
        stopBackspaceRepeat()
    }

    private func press(_ view: KeyView) {
        // Haptic first — before any rendering work — so the tick lands with
        // the finger, not after it. Soft intensity to match the system feel.
        if playsHaptics { haptics.impactOccurred(intensity: 0.8) }
        if playsSounds { UIDevice.current.playInputClick() }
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

/// Suggestion bar matching the iOS predictive bar: taller, literal typed
/// text quoted on the left, and the autocorrect candidate on a full-height
/// capsule (not bold).
final class SuggestionBarView: UIView {

    var onTap: ((Suggestion) -> Void)?

    var appearance: UIKeyboardAppearance = .light {
        didSet { restyle() }
    }

    private var suggestions: [Suggestion] = []

    /// Tap targets span the full bar column; the visual pill and label are
    /// separate so the pill can be pill-sized while presses stay easy.
    private let buttons: [UIButton] = (0..<3).map { _ in UIButton(type: .custom) }

    private let pills: [UIView] = (0..<3).map { _ in
        let view = UIView()
        view.layer.cornerCurve = .continuous
        view.isUserInteractionEnabled = false
        return view
    }

    private let labels: [UILabel] = (0..<3).map { _ in
        let label = UILabel()
        label.font = .systemFont(ofSize: 17)
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        label.isUserInteractionEnabled = false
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
            addSubview(button)
        }
    }

    /// Any pressed suggestion lights up with the pill, like the system bar.
    /// Restyle async so isHighlighted has settled (else the pill lingers).
    @objc private func pressChanged() {
        DispatchQueue.main.async { [weak self] in self?.restyle() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ suggestions: [Suggestion]) {
        self.suggestions = suggestions
        restyle()
    }

    private func restyle() {
        let dark = appearance == .dark
        let textColor: UIColor = dark ? .white : .black
        for index in 0..<3 {
            let suggestion = index < suggestions.count ? suggestions[index] : nil
            var title = suggestion?.text ?? ""
            if suggestion?.isLiteral == true, suggestions.count > 1 {
                title = "\u{201C}\(title)\u{201D}"
            }
            labels[index].text = title
            labels[index].textColor = textColor
            // The would-be-applied candidate sits on a capsule, like iOS —
            // and any candidate lights up with the pill while pressed.
            let pillColor = dark ? UIColor(white: 1, alpha: 0.24) : UIColor.white
            if buttons[index].isHighlighted, suggestion != nil {
                pills[index].backgroundColor = dark
                    ? UIColor(white: 1, alpha: 0.32)
                    : UIColor(white: 1, alpha: 0.85)
                pills[index].isHidden = false
            } else {
                pills[index].isHidden = suggestion?.isAutocorrect != true
                pills[index].backgroundColor = pillColor
            }
            buttons[index].isEnabled = suggestion != nil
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
        // iOS draws a ~17pt container lip above the extension's view, so the
        // pill anchors to our top edge — as tall as the drawable area allows
        // while staying near visual center. Tap targets span the full bar.
        let slot = bounds.width / 3
        let pillHeight: CGFloat = 27
        for index in 0..<3 {
            // Tap zone covers the pill plus a hair below it — the rest of
            // the bar's height belongs to the top key row (fast typing
            // lands high; the system routes that fringe to the keys).
            buttons[index].frame = CGRect(
                x: CGFloat(index) * slot, y: 0, width: slot, height: pillHeight + 1
            )
            let column = CGRect(x: CGFloat(index) * slot, y: 0, width: slot, height: bounds.height)
            pills[index].frame = CGRect(x: column.minX + 4, y: 0, width: slot - 8, height: pillHeight)
            pills[index].layer.cornerRadius = pillHeight / 2
            labels[index].frame = pills[index].frame
        }
        for (index, separator) in separators.enumerated() {
            separator.frame = CGRect(
                x: slot * CGFloat(index + 1) - 0.5,
                y: 5,
                width: 1,
                height: pillHeight - 10
            )
        }
    }
}
#endif
