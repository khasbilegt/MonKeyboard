#if canImport(UIKit)
import UIKit

/// A single key, styled after the system keyboard.
final class KeyView: UIControl {

    let key: Key
    var onTap: ((Key) -> Void)?
    /// Whether to show the enlarged-character balloon on press (iPhone only,
    /// like the system keyboard — iPads don't show key popups).
    var showsPopup = true
    var playsSounds = true

    private let label = UILabel()
    private let imageView = UIImageView()
    private let background = UIView()
    /// Input-mode watermark on the space bar ("МО"), like the system keyboard.
    private let watermark = UILabel()
    private var popup: UILabel?
    private var repeatTimer: Timer?
    private var alternateTimer: Timer?
    private var alternateActive = false
    private var appearance: UIKeyboardAppearance = .light

    private var isSpecial: Bool {
        switch key.action {
        case .input, .space: return false
        default: return true
        }
    }

    private var repeatsOnHold: Bool {
        key.action == .backspace
    }

    init(key: Key) {
        self.key = key
        super.init(frame: .zero)

        background.isUserInteractionEnabled = false
        background.layer.cornerRadius = 9
        background.layer.cornerCurve = .continuous
        background.layer.shadowColor = UIColor.black.cgColor
        background.layer.shadowOpacity = 0.30
        background.layer.shadowRadius = 0
        background.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(background)

        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        imageView.contentMode = .center
        watermark.font = .systemFont(ofSize: 11, weight: .medium)
        watermark.textAlignment = .right
        watermark.isHidden = true
        background.addSubview(label)
        background.addSubview(imageView)
        background.addSubview(watermark)

        addTarget(self, action: #selector(touchDown), for: .touchDown)
        addTarget(self, action: #selector(touchUp), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        addTarget(self, action: #selector(tapped), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isAccessibilityElement: Bool {
        get { true }
        set {}
    }

    override var accessibilityTraits: UIAccessibilityTraits {
        get { .keyboardKey }
        set {}
    }

    override var accessibilityLabel: String? {
        get {
            switch key.action {
            case .input(let text): text
            case .space: "зай"
            case .return: "буцах"
            case .shift: "shift"
            case .backspace: "delete"
            case .switchLayer(.numbers): "123"
            case .switchLayer(.symbols): "#+="
            case .switchLayer(.letters): "АБВ"
            case .nextKeyboard: "Next keyboard"
            }
        }
        set {}
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Touch target is the full cell; the visible key fills it (gaps are
        // provided by the grid spacing).
        background.frame = bounds
        label.frame = background.bounds
        imageView.frame = background.bounds
        watermark.frame = background.bounds.insetBy(dx: 8, dy: 4)
    }

    func render(shift: ShiftState, appearance: UIKeyboardAppearance) {
        self.appearance = appearance
        let dark = appearance == .dark
        background.backgroundColor = keyColor(pressed: false)
        label.textColor = dark ? .white : .black
        imageView.tintColor = dark ? .white : .black

        label.isHidden = true
        imageView.isHidden = true
        watermark.isHidden = true

        switch key.action {
        case .input(let text):
            label.isHidden = false
            label.font = .systemFont(ofSize: text.first?.isLetter == true ? 23 : 21)
            label.text = shift.isUppercased ? text.uppercased() : text
        case .space:
            watermark.isHidden = false
            watermark.text = "МО"
            watermark.textColor = (dark ? UIColor.white : .black).withAlphaComponent(0.35)
        case .return:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "return.left",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)
            )
        case .shift:
            imageView.isHidden = false
            let symbol = switch shift {
            case .lowercase: "shift"
            case .shifted: "shift.fill"
            case .capsLock: "capslock.fill"
            }
            imageView.image = UIImage(
                systemName: symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
            )
            // Engaged shift inverts the key like the system keyboard.
            if shift.isUppercased {
                background.backgroundColor = .white
                imageView.tintColor = .black
            }
        case .backspace:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "delete.left",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
            )
        case .switchLayer(let layer):
            label.isHidden = false
            label.font = .systemFont(ofSize: 16)
            label.text = switch layer {
            case .letters: "АБВ"
            case .numbers: "123"
            case .symbols: "#+="
            }
        case .nextKeyboard:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "globe",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
            )
        }
    }

    private func keyColor(pressed: Bool) -> UIColor {
        let dark = appearance == .dark
        if dark {
            let base: CGFloat = isSpecial ? 0.14 : 0.30
            return UIColor(white: 1, alpha: pressed ? base + 0.15 : base)
        }
        let gray = UIColor(red: 0.68, green: 0.70, blue: 0.75, alpha: 1)
        if isSpecial {
            return pressed ? .white : gray
        }
        return pressed ? gray : .white
    }

    // MARK: - Touch handling

    @objc private func touchDown() {
        if playsSounds { UIDevice.current.playInputClick() }

        if case .input = key.action {
            showPopup()
        } else {
            background.backgroundColor = keyColor(pressed: true)
        }

        if repeatsOnHold {
            onTap?(key)
            startRepeating()
        }

        if !key.alternates.isEmpty {
            alternateActive = false
            alternateTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                guard let self else { return }
                self.alternateActive = true
                self.popup?.text = self.key.alternates[0]
            }
        }
    }

    @objc private func touchUp() {
        hidePopup()
        stopRepeating()
        alternateTimer?.invalidate()
        alternateTimer = nil
        background.backgroundColor = keyColor(pressed: false)
    }

    @objc private func tapped() {
        guard !repeatsOnHold else { return } // backspace fires on touch down
        if alternateActive, let alternate = key.alternates.first {
            alternateActive = false
            onTap?(Key(.input(alternate))) // long-press ш → щ, ь → ъ
            return
        }
        onTap?(key)
    }

    // MARK: - Backspace auto-repeat

    private func startRepeating() {
        var ticks = 0
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self else { return }
                ticks += 1
                // System behavior: after ~2s of repeats, accelerate.
                let fires = ticks > 20 ? 3 : 1
                for _ in 0..<fires { self.onTap?(self.key) }
            }
        }
    }

    private func stopRepeating() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }

    // MARK: - Key popup balloon

    private func showPopup() {
        guard showsPopup else {
            background.backgroundColor = keyColor(pressed: true)
            return
        }
        let dark = appearance == .dark

        let balloon = popup ?? {
            let view = UILabel()
            view.textAlignment = .center
            view.font = .systemFont(ofSize: 34)
            view.layer.cornerRadius = 9
            view.layer.cornerCurve = .continuous
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = 0.25
            view.layer.shadowRadius = 6
            view.layer.shadowOffset = CGSize(width: 0, height: 2)
            view.isUserInteractionEnabled = false
            addSubview(view)
            popup = view
            return view
        }()

        balloon.text = label.text
        balloon.textColor = dark ? .white : .black
        // cornerRadius requires the color on the layer, shadow needs no mask.
        balloon.layer.backgroundColor = (dark
            ? UIColor(red: 0.42, green: 0.42, blue: 0.44, alpha: 1)
            : UIColor.white).cgColor

        let width = max(bounds.width * 1.6, 46)
        let height = bounds.height * 1.24
        balloon.frame = CGRect(
            x: (bounds.width - width) / 2,
            y: -height - 6,
            width: width,
            height: height
        )
        balloon.isHidden = false
        layer.zPosition = 100
    }

    private func hidePopup() {
        popup?.isHidden = true
        layer.zPosition = 0
    }
}
#endif
