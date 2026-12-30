#if canImport(UIKit)
import CoreText
import UIKit

/// A single key: rendering and press visuals only. All touch handling lives
/// in KeyboardView so fingers can glide between keys, type with two thumbs,
/// and long-press — exactly like the system keyboard.
final class KeyView: UIView {

    let key: Key
    /// Whether to show the enlarged-character callout on press (iPhone only).
    var showsPopup = true
    /// Vertical space available above the key for the callout balloon.
    var calloutMaxRise: CGFloat = 66
    /// The touch frame fills the surrounding gaps (contiguous tiles, like
    /// the system keyboard); the visible keycap is inset by these margins.
    var visualInsets: UIEdgeInsets = .zero {
        didSet { setNeedsLayout() }
    }

    var visualFrameInSelf: CGRect { bounds.inset(by: visualInsets) }
    /// Drawn as the iOS number pad: big digits with their phone letters
    /// underneath, and the pad's controls (delete, АБВ) as bare glyphs with no
    /// keycap until pressed. Pad keys never raise a callout, like the system's.
    var padStyle = false
    /// One of the pad's symbols in the suggestion bar's band: a bare glyph,
    /// keycap only while pressed.
    var stripStyle = false
    /// Return as the system's blue ✓ (emoji search).
    var doneStyle = false
    /// The microphone key while it listens: filled, like shift in caps lock.
    var isListening = false

    private let label = UILabel()
    /// Caption of the key that returns to the letter layer: the letter
    /// layer's own alphabet (АБВ, or ABC on the Latin layer).
    var lettersTitle = "АБВ"
    /// The pad's phone letters under a digit ("ABC" under 2).
    private let subtitle = UILabel()
    private let imageView = UIImageView()
    private let background = UIView()
    /// Input-mode watermark on the space bar ("МО"), like the system keyboard.
    private let watermark = UILabel()
    /// Build/version watermark on the space bar's left, mirroring "МО" in
    /// font, colour and baseline — a dev aid to read the running build
    /// straight off the keyboard.
    private let versionWatermark = UILabel()
    private var callout: KeyCalloutView?
    private var appearance: UIKeyboardAppearance = .light
    /// Pressed visual persists across re-renders for the whole press (the
    /// engine re-renders on every keystroke, e.g. backspace-on-touch-down).
    private var isPressedVisual = false
    private var isUppercase = false
    /// Set by KeyboardView: the row with the space bar.
    var isBottomRow = true
    /// Where the label's baseline goes, below the keycap's centre; nil
    /// centres the label.
    private var keycapBaseline: CGFloat? {
        didSet { if oldValue != keycapBaseline { setNeedsLayout() } }
    }

    var isSpecial: Bool {
        switch key.action {
        case .input, .space: return false
        default: return true
        }
    }

    /// Running bundle's version, read once. In the extension this is the .appex
    /// (now stamped with the build number via Info.plist); in the Lab it's the
    /// app. "?" only if the keys are ever missing.
    private static let versionString: String = {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "v\(short) (\(build))"
    }()

    /// Keycap corner, continuous curve; matched to the system keys' corner
    /// profile on device screenshots (9 was visibly rounder).
    static let cornerRadius: CGFloat = 7.5

    /// The system's space-bar "МО": SF Pro compressed, regular weight. Size
    /// fitted to its device-measured 9.67 pt cap height (and the pair's
    /// 12.67 pt ink width); the glyphs' ink ends 5.67 pt from the key's
    /// right edge, baseline 6 pt above its bottom.
    static let watermarkFont = UIFont.systemFont(ofSize: 13.7, weight: .regular, width: .compressed)
    private static let watermarkRightInset: CGFloat = 5
    private static let watermarkBaselineInset: CGFloat = 6
    private static let versionLeftInset: CGFloat = 5.4

    init(key: Key) {
        self.key = key
        super.init(frame: .zero)
        isUserInteractionEnabled = false // KeyboardView orchestrates touches

        background.layer.cornerRadius = Self.cornerRadius
        background.layer.cornerCurve = .continuous
        // iOS 26 keys are flat — no drop shadow.
        addSubview(background)

        label.textAlignment = .center
        // Never shrink keycap glyphs — the system lets wide letters (Ю Ж Ш)
        // run close to the key edges at full size.
        label.adjustsFontSizeToFitWidth = false
        label.clipsToBounds = false
        imageView.contentMode = .center
        watermark.font = Self.watermarkFont
        watermark.textAlignment = .right
        watermark.isHidden = true
        versionWatermark.font = Self.watermarkFont
        versionWatermark.textAlignment = .left
        versionWatermark.isHidden = true
        subtitle.textAlignment = .center
        subtitle.isHidden = true
        background.addSubview(label)
        background.addSubview(subtitle)
        background.addSubview(imageView)
        background.addSubview(watermark)
        background.addSubview(versionWatermark)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Accessibility (XCUITest drives keys through these)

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
            case .switchLayer(.numpad): "numpad"
            case .nextKeyboard: "Next keyboard"
            case .emoji: "emoji"
            case .dictation: isListening ? "яриа таних зогсоох" : "яриа таних"
            }
        }
        set {}
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        background.frame = visualFrameInSelf
        label.frame = background.bounds
        if let baseline = keycapBaseline, let font = label.font {
            label.frame = CGRect(x: 0, y: background.bounds.midY + baseline - font.ascender,
                                 width: background.bounds.width, height: font.lineHeight)
        }
        subtitle.frame = .zero
        if padStyle, !stripStyle, case .input = key.action {
            // Digit in the upper part, letters below it. Every digit sits at
            // the same height whether or not it has letters (1 and 0 don't),
            // as on the system pad.
            let bounds = background.bounds
            label.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height * 0.64)
            subtitle.frame = CGRect(
                x: 0, y: bounds.height * 0.64, width: bounds.width, height: bounds.height * 0.3
            )
        }
        // The system's arrows sit a touch below the centre.
        imageView.frame = background.bounds.offsetBy(dx: 0, dy: key.action == .emoji ? 0 : 0.4)
        let font = Self.watermarkFont
        watermark.frame = CGRect(
            x: 0,
            y: background.bounds.height - Self.watermarkBaselineInset - font.ascender,
            width: background.bounds.width - Self.watermarkRightInset,
            height: font.lineHeight
        )
        // Mirrors "МО": same baseline, ink 5.67 pt in from the left edge
        // ("v" starts 0.28 pt inside its advance).
        versionWatermark.frame = CGRect(
            x: Self.versionLeftInset,
            y: background.bounds.height - Self.watermarkBaselineInset - font.ascender,
            width: background.bounds.width / 2,
            height: font.lineHeight
        )
    }

    // MARK: - Rendering

    func render(shift: ShiftState, appearance: UIKeyboardAppearance) {
        self.appearance = appearance
        let dark = appearance == .dark
        isUppercase = shift.isUppercased
        isShiftOn = key.action == .shift && shift != .lowercase
        background.backgroundColor = keyColor(pressed: isPressedVisual)
        label.textColor = dark ? .white : .black
        imageView.tintColor = dark ? .white : .black

        keycapBaseline = nil
        label.isHidden = true
        subtitle.isHidden = true
        imageView.isHidden = true
        watermark.isHidden = true
        versionWatermark.isHidden = true

        switch key.action {
        case .input(let text) where stripStyle:
            label.isHidden = false
            // Punctuation glyphs are tiny at text weights; a heavier face keeps
            // . and , findable. The hyphen is drawn as the wider minus sign
            // but still types "-", which is what fields and parsers expect.
            label.font = .systemFont(ofSize: 22, weight: .medium)
            label.text = text == "-" ? "−" : text
        case .input(let text) where padStyle:
            label.isHidden = false
            label.font = .systemFont(ofSize: 24)
            label.text = text
            if let letters = MongolianLayout.numpadLetters[text] {
                subtitle.isHidden = false
                subtitle.attributedText = NSAttributedString(string: letters, attributes: [
                    .font: UIFont.systemFont(ofSize: 8.5, weight: .semibold),
                    .kern: 1.5,
                    .foregroundColor: dark ? UIColor.white : UIColor.black,
                ])
            }
        case .input(let text):
            label.isHidden = false
            let shown = Self.keycapQuotes[text] ?? (shift.isUppercased ? text.uppercased() : text)
            let glyph = KeycapGlyph(shown)
            label.font = glyph.font
            label.text = shown
            keycapBaseline = glyph.baseline
        case .space:
            watermark.isHidden = false
            watermark.text = "МО"
            watermark.textColor = (dark ? UIColor.white : .black).withAlphaComponent(0.30)
            versionWatermark.isHidden = false
            versionWatermark.text = Self.versionString
            versionWatermark.textColor = (dark ? UIColor.white : .black).withAlphaComponent(0.30)
        case .return where doneStyle:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "checkmark",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
            )
            imageView.tintColor = .white
        case .return:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "return.left",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 19.2, weight: .regular)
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
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 19.5, weight: .regular)
            )
        case .backspace:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: isPressedVisual ? "delete.left.fill" : "delete.left",
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: padStyle ? 19 : 19.5, weight: .regular
                )
            )
        case .switchLayer(let layer):
            label.isHidden = false
            // The two that swap the numbers and symbols, beside the
            // punctuation, are smaller than the one in the bottom row.
            label.font = layer == .symbols ? KeycapGlyph.raised(size: 13.5, weight: .medium)
                : .systemFont(ofSize: isBottomRow ? 18 : 15)
            keycapBaseline = layer == .symbols ? 4.1 : isBottomRow ? 5.8 : 5.4
            label.text = switch layer {
            case .letters: lettersTitle
            case .numbers, .numpad: "123"
            case .symbols: "#+="
            }
        case .nextKeyboard:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "globe",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            )
        case .emoji:
            imageView.isHidden = false
            imageView.image = dark ? EmojiKeyIcon.solid : EmojiKeyIcon.line
        case .dictation:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: isListening ? "mic.fill" : "mic",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.5, weight: .regular)
            )
        }
    }

    /// The system draws these keys with the curly mark, though they type the
    /// straight one.
    private static let keycapQuotes = ["\"": "”", "'": "’"]

    /// Shift is on: the dark keyboard lights its key as well as filling the
    /// arrow. The microphone does the same while it listens.
    private var isShiftOn = false

    private func keyColor(pressed: Bool) -> UIColor {
        let dark = appearance == .dark
        if doneStyle, key.action == .return {
            // The system's blue done key, sampled from
            // screenshots: rgb(0,122,255), the same in dark and light.
            let blue = UIColor(red: 0, green: 122 / 255, blue: 1, alpha: 1)
            return pressed ? blue.withAlphaComponent(0.7) : blue
        }
        // The pad's controls float on the panel; pressing lights a keycap.
        if padStyle, isSpecial || stripStyle, !pressed { return .clear }
        // Sampled on the system keyboard, iOS 26 and 27. Letters and specials
        // share one fill at rest; pressed, a special key changes more, since
        // no callout rises from it.
        let special = isSpecial || key.action == .space
        if dark {
            // Gray 68, 105 and 130 over the panel's 32.
            if special, pressed || isShiftOn || isListening { return UIColor(white: 1, alpha: 0.44) }
            return UIColor(white: 1, alpha: pressed ? 0.327 : 0.16)
        }
        guard pressed else { return .white }
        return special
            ? UIColor(red: 197 / 255, green: 197 / 255, blue: 201 / 255, alpha: 1)
            : UIColor(white: 227 / 255, alpha: 1)
    }

    // MARK: - Press visuals (driven by KeyboardView)

    func setPressed(_ pressed: Bool) {
        isPressedVisual = pressed
        background.backgroundColor = keyColor(pressed: pressed)
        if key.action == .backspace {
            imageView.image = UIImage(
                systemName: pressed ? "delete.left.fill" : "delete.left",
                withConfiguration: imageView.image?.symbolConfiguration
            )
        }
        if pressed, case .input = key.action, showsPopup, !padStyle {
            showCallout { callout, keycap, width in
                callout.showTile(label.text ?? "", font: label.font, key: keycap, width: width,
                                 rise: calloutMaxRise, dark: appearance == .dark)
            }
        }
        if !pressed { hideCallout() }
    }

    /// Space-bar cursor mode blanks all keycaps, system-style.
    func setGlyphsHidden(_ hidden: Bool) {
        let alpha: CGFloat = hidden ? 0 : 1
        label.alpha = alpha
        subtitle.alpha = alpha
        imageView.alpha = alpha
        watermark.alpha = alpha
        versionWatermark.alpha = alpha
    }

    /// The key has been held: the callout turns into the strip of its other
    /// characters, with the finger still on the key's own.
    func showAlternates(selected: Int) {
        let options = key.alternates.map { isUppercase ? $0.uppercased() : $0 }
        showCallout { callout, keycap, width in
            callout.showOptions(options, selected: selected, font: label.font, key: keycap,
                                width: width, rise: calloutMaxRise, dark: appearance == .dark)
        }
    }

    func selectAlternate(_ index: Int) { callout?.select(index) }

    /// Finger travel from one option of the strip to the next.
    var alternatePitch: CGFloat { KeyCalloutView.optionPitch(keyWidth: visualFrameInSelf.width) }

    /// Lay out the callout around the visible keycap, not the touch tile, in
    /// coordinates that start at the keyboard's left edge.
    private func showCallout(_ configure: (KeyCalloutView, CGRect, CGFloat) -> Void) {
        let view = callout ?? {
            let view = KeyCalloutView()
            addSubview(view)
            callout = view
            return view
        }()
        configure(view, visualFrameInSelf.offsetBy(dx: frame.minX, dy: 0), superview?.bounds.width ?? bounds.width)
        view.frame.origin.x -= frame.minX
        view.isHidden = false
        layer.zPosition = 100
    }

    private func hideCallout() {
        callout?.isHidden = true
        layer.zPosition = 0
    }
}

/// Size and baseline of a character on its keycap, measured key by key on the
/// iOS 27 system keyboard: small letters are drawn larger than capitals, and
/// several marks have a size or height of their own.
struct KeycapGlyph {
    let font: UIFont
    /// Below the keycap's centre.
    let baseline: CGFloat

    init(_ text: String) {
        if text.first?.isLetter == true {
            font = .systemFont(ofSize: text == text.uppercased() ? 22 : 24.5)
            baseline = 6.2
            return
        }
        let (size, baseline) = Self.marks[text] ?? (22, 6.25)
        // The raised forms SF has for brackets, dashes and signs beside
        // capitals and digits.
        font = Self.lowForms.contains(text) ? .systemFont(ofSize: size) : Self.raised(size: size)
        self.baseline = baseline
    }

    static func raised(size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        let plain = UIFont.systemFont(ofSize: size, weight: weight)
        return UIFont(descriptor: plain.fontDescriptor.addingAttributes([.featureSettings: [[
            UIFontDescriptor.FeatureKey.type: kCaseSensitiveLayoutType,
            UIFontDescriptor.FeatureKey.selector: kCaseSensitiveLayoutOnSelector,
        ]]]), size: size)
    }

    private static let lowForms: Set<String> = [":", "#", "•"]
    private static let marks: [String: (CGFloat, CGFloat)] = [
        "/": (19.8, 5.2), "\\": (19.8, 5.2), "|": (19.8, 5.2),
        ":": (24.5, 7.0), ";": (21, 6.2), ".": (25, 9.7), ",": (25, 9.7),
        "&": (21.6, 6.6), "@": (22, 6.9), "#": (25, 7.3), "%": (21.5, 6.2),
        "*": (20.5, 6.0), "=": (18.8, 5.2), "_": (21, 9.8), "~": (22, 4.6),
        "<": (22, 6.2), ">": (22, 6.2), "₽": (22, 7.2), "•": (35, 8.6),
    ]
}

#endif
