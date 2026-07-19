#if canImport(UIKit)
import UIKit

/// The full keyboard: suggestion bar + key grid.
///
/// Layout is computed manually from the current bounds width (never the
/// device), so landscape, Split View, floating, and iPad share one path.
public final class KeyboardView: UIView, UIInputViewAudioFeedback {

    public override init(frame: CGRect) {
        super.init(frame: frame)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError() }

    public var onKey: ((Key) -> Void)?
    public var onNextKeyboard: ((UIView) -> Void)?
    public var onCapsLock: (() -> Void)?
    public var onSuggestion: ((Suggestion) -> Void)? {
        didSet { suggestionBar.onTap = onSuggestion }
    }

    public var appearance: UIKeyboardAppearance = .light {
        didSet { renderKeys() }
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

    public var playsSounds = true {
        didSet {
            keyViews.flatMap { $0 }.forEach { $0.playsSounds = playsSounds }
        }
    }

    private let suggestionBar = SuggestionBarView()
    private var keyViews: [[KeyView]] = []
    private var currentLayer: Layer?
    private var currentShift: ShiftState = .lowercase
    private var lastShiftTap: TimeInterval = 0

    public var enableInputClicksWhenVisible: Bool { true }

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
                view.playsSounds = playsSounds
                view.onTap = { [weak self] tapped in
                    self?.dispatch(tapped, from: view)
                }
                addSubview(view)
                return view
            }
        }
        setNeedsLayout()
    }

    private func dispatch(_ key: Key, from view: KeyView) {
        switch key.action {
        case .nextKeyboard:
            onNextKeyboard?(view)
        case .shift:
            // Double-tap within 0.3s engages caps lock, like the system keyboard.
            let now = CACurrentMediaTime()
            if now - lastShiftTap < 0.3 {
                onCapsLock?()
            } else {
                onKey?(key)
            }
            lastShiftTap = now
        default:
            onKey?(key)
        }
    }

    private func renderKeys() {
        for view in keyViews.flatMap({ $0 }) {
            view.render(shift: currentShift, appearance: appearance)
        }
        suggestionBar.appearance = appearance
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard !keyViews.isEmpty else { return }

        let m = KeyboardMetrics.forWidth(bounds.width)
        suggestionBar.frame = CGRect(x: 0, y: 0, width: bounds.width, height: m.suggestionBarHeight)
        for row in keyViews {
            for view in row { view.showsPopup = m.showsKeyPopups }
        }

        let contentWidth = bounds.width - 2 * m.horizontalInset
        // A width unit is sized so the widest row (most units) fills the row.
        let maxUnits = keyViews
            .map { row in row.reduce(CGFloat(0)) { $0 + $1.key.width } }
            .max() ?? 1

        var y = m.suggestionBarHeight + 4
        for row in keyViews {
            let units = row.reduce(CGFloat(0)) { $0 + $1.key.width }
            let gaps = CGFloat(row.count - 1) * m.keyGap
            let unitWidth = (contentWidth - gaps) / maxUnits
            let rowWidth = units * unitWidth + gaps
            var x = m.horizontalInset + (contentWidth - rowWidth) / 2

            for view in row {
                let w = view.key.width * unitWidth
                view.frame = CGRect(x: x, y: y, width: w, height: m.rowHeight)
                x += w + m.keyGap
            }
            y += m.rowHeight + m.rowGap
        }
    }
}

/// Three-slot suggestion bar styled like the iOS predictive bar: literal
/// typed text quoted on the left, autocorrect candidate bold in the middle,
/// thin separators between occupied slots.
final class SuggestionBarView: UIView {

    var onTap: ((Suggestion) -> Void)?

    var appearance: UIKeyboardAppearance = .light {
        didSet { restyle() }
    }

    private var suggestions: [Suggestion] = []

    private let buttons: [UIButton] = (0..<3).map { _ in
        let button = UIButton(type: .custom)
        button.titleLabel?.font = .systemFont(ofSize: 16)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.7
        return button
    }

    private let separators: [UIView] = (0..<2).map { _ in UIView() }

    override init(frame: CGRect) {
        super.init(frame: frame)
        buttons.enumerated().forEach { index, button in
            button.tag = index
            button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
            addSubview(button)
        }
        separators.forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ suggestions: [Suggestion]) {
        self.suggestions = suggestions
        restyle()
    }

    private func restyle() {
        let textColor: UIColor = appearance == .dark ? .white : .black
        for (index, button) in buttons.enumerated() {
            let suggestion = index < suggestions.count ? suggestions[index] : nil
            // Slot 0 is the literal typed text; iOS quotes it while
            // corrections are on offer.
            var title = suggestion?.text ?? ""
            if index == 0, suggestions.count > 1, !title.isEmpty {
                title = "\u{201C}\(title)\u{201D}"
            }
            button.setTitle(title, for: .normal)
            button.setTitleColor(textColor, for: .normal)
            button.titleLabel?.font = .systemFont(
                ofSize: 16,
                weight: suggestion?.isAutocorrect == true ? .semibold : .regular
            )
            button.isEnabled = suggestion != nil
        }
        for (index, separator) in separators.enumerated() {
            separator.backgroundColor = (appearance == .dark ? UIColor.white : .black)
                .withAlphaComponent(0.12)
            separator.isHidden = suggestions.count <= index + 1
        }
    }

    @objc private func tapped(_ sender: UIButton) {
        guard sender.tag < suggestions.count else { return }
        onTap?(suggestions[sender.tag])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let slot = bounds.width / 3
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * slot, y: 0, width: slot, height: bounds.height)
                .insetBy(dx: 6, dy: 4)
        }
        for (index, separator) in separators.enumerated() {
            separator.frame = CGRect(
                x: slot * CGFloat(index + 1) - 0.5,
                y: bounds.height * 0.22,
                width: 1,
                height: bounds.height * 0.56
            )
        }
    }
}

#endif
