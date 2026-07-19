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

    public var appearance: UIKeyboardAppearance = .light {
        didSet { renderKeys() }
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

        let layout = MongolianLayout.layout(for: layer)
        let popups = KeyboardMetrics.forWidth(bounds.width).showsKeyPopups
        keyViews = layout.rows.map { row in
            row.map { key in
                let view = KeyView(key: key)
                view.showsPopup = popups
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

/// Three-slot suggestion bar; M2 wires real candidates into it.
final class SuggestionBarView: UIView {

    public var appearance: UIKeyboardAppearance = .light {
        didSet {
            for label in labels {
                label.textColor = appearance == .dark ? .white : .black
            }
        }
    }

    private let labels: [UILabel] = (0..<3).map { _ in
        let label = UILabel()
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 16)
        label.adjustsFontSizeToFitWidth = true
        return label
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        labels.forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ suggestions: [Suggestion]) {
        for (index, label) in labels.enumerated() {
            let suggestion = index < suggestions.count ? suggestions[index] : nil
            label.text = suggestion?.text
            label.font = .systemFont(ofSize: 16, weight: suggestion?.isAutocorrect == true ? .semibold : .regular)
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let slot = bounds.width / 3
        for (index, label) in labels.enumerated() {
            label.frame = CGRect(x: CGFloat(index) * slot, y: 0, width: slot, height: bounds.height)
                .insetBy(dx: 8, dy: 4)
        }
    }
}

#endif
