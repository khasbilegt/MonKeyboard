#if canImport(UIKit)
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
    private var callout: CalloutView?
    private var appearance: UIKeyboardAppearance = .light
    /// Pressed visual persists across re-renders for the whole press (the
    /// engine re-renders on every keystroke, e.g. backspace-on-touch-down).
    private var isPressedVisual = false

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
    /// The system draws letters a little above the keycap's centre:
    /// measured 1.2 pt high where a centred label lands 0.3 pt low.
    static let letterLift: CGFloat = 1.5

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
            }
        }
        set {}
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        background.frame = visualFrameInSelf
        label.frame = background.bounds
        if !padStyle, !stripStyle, case .input = key.action {
            label.frame = background.bounds.offsetBy(dx: 0, dy: -Self.letterLift)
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
        imageView.frame = background.bounds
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
        background.backgroundColor = keyColor(pressed: isPressedVisual)
        label.textColor = dark ? .white : .black
        imageView.tintColor = dark ? .white : .black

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
            label.font = .systemFont(ofSize: text.first?.isLetter == true ? 22 : 23)
            label.text = shift.isUppercased ? text.uppercased() : text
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
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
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
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            )
        case .backspace:
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "delete.left",
                withConfiguration: UIImage.SymbolConfiguration(
                    pointSize: padStyle ? 19 : 18, weight: padStyle ? .regular : .medium
                )
            )
        case .switchLayer(let layer):
            label.isHidden = false
            label.font = .systemFont(ofSize: layer == .symbols ? 14 : 16)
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
            // A line icon, not a colour emoji, as on the system keyboard,
            // where it is drawn 19 pt square.
            imageView.isHidden = false
            imageView.image = UIImage(
                systemName: "face.smiling",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .regular)
            )
        }
    }

    private func keyColor(pressed: Bool) -> UIColor {
        let dark = appearance == .dark
        if doneStyle, key.action == .return {
            // The system's blue done key, sampled from the owner's
            // screenshots: rgb(0,122,255), the same in dark and light.
            let blue = UIColor(red: 0, green: 122 / 255, blue: 1, alpha: 1)
            return pressed ? blue.withAlphaComponent(0.7) : blue
        }
        // The pad's controls float on the panel; pressing lights a keycap.
        if padStyle, isSpecial || stripStyle, !pressed { return .clear }
        if dark {
            // Device-sampled against the system Mongolian keyboard in the
            // same host (2026-11-03): letters and specials share one fill,
            // gray 69 over the panel's 33 — our old 0.20 letters read 77.
            if pressed { return UIColor(white: 1, alpha: 0.32) }
            return UIColor(white: 1, alpha: 0.16)
        }
        // iOS 26 light mode: every key is white; pressed turns gray
        // (sampled rgb 205,206,207). No more two-tone.
        return pressed
            ? UIColor(red: 0.804, green: 0.808, blue: 0.812, alpha: 1)
            : .white
    }

    // MARK: - Press visuals (driven by KeyboardView)

    func setPressed(_ pressed: Bool) {
        isPressedVisual = pressed
        if pressed, case .input = key.action, showsPopup, !padStyle {
            showCallout(text: label.text ?? "")
            return
        }
        background.backgroundColor = keyColor(pressed: pressed)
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

    /// Long-press: swap the callout to the alternate character (ш→щ, ь→ъ).
    func showAlternateInCallout() {
        guard let alternate = key.alternates.first else { return }
        showCallout(text: alternate)
    }

    private func showCallout(text: String) {
        let view = callout ?? {
            let view = CalloutView()
            addSubview(view)
            callout = view
            return view
        }()
        // Edge keys: the balloon goes flush with the key's outer edge and
        // the screen side renders flat, like the system callout. All
        // geometry is relative to the visible keycap, not the touch tile.
        let visual = visualFrameInSelf
        var edge = 0
        if let container = superview {
            let overhang = (max(visual.width * 1.55, 52) - visual.width) / 2
            if frame.minX + visualInsets.left < overhang {
                edge = -1
            } else if container.bounds.width - (frame.maxX - visualInsets.right) < overhang {
                edge = 1
            }
        }
        view.configure(
            text: text,
            keySize: visual.size,
            maxRise: calloutMaxRise,
            edge: edge,
            dark: appearance == .dark,
            keyColor: keyColor(pressed: false)
        )
        view.frame.origin.x += visual.minX
        view.frame.origin.y += visual.minY
        view.isHidden = false
        layer.zPosition = 100
    }

    private func hideCallout() {
        callout?.isHidden = true
        layer.zPosition = 0
    }
}

/// The system-style key callout: an enlarged balloon that tapers down into
/// the key itself, drawn as one continuous shape.
private final class CalloutView: UIView {

    private let shape = CAShapeLayer()
    private let text = UILabel()

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(shape)
        text.textAlignment = .center
        text.font = .systemFont(ofSize: 36, weight: .light)
        addSubview(text)

        shape.shadowColor = UIColor.black.cgColor
        shape.shadowOpacity = 0.30
        shape.shadowRadius = 5
        shape.shadowOffset = CGSize(width: 0, height: 2)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(text string: String, keySize: CGSize, maxRise: CGFloat, edge: Int, dark: Bool, keyColor: UIColor) {
        let keyWidth = keySize.width
        let balloonWidth = max(keyWidth * 1.55, 52)
        // `balloonCap` is the balloon height where there's room (lower rows);
        // `neck` is the balloon→key gap. On the tight top row the popup can't
        // draw above the keyboard window, so balloon + neck must fit `rise`.
        // Allocate balloon-first: the neck gives up its height (down to
        // `neckFloor`) before the balloon does, so the balloon keeps room for
        // the enlarged glyph instead of both shrinking together and crowding
        // the letter against the balloon's top edge. The waist drops into the
        // key (which has room), so it needn't compress.
        let idealNeck: CGFloat = 14
        let balloonCap: CGFloat = 40
        let neckFloor: CGFloat = 3
        let rise = min(balloonCap + idealNeck, maxRise)
        let balloonHeight = min(balloonCap, rise - neckFloor)
        let neck = rise - balloonHeight
        let waistDrop: CGFloat = 18
        // The glyph sits a touch below the balloon's centre, scaled with the
        // balloon so the compressed top row keeps the same proportion.
        let glyphDrop = 4 * balloonHeight / balloonCap
        let height = balloonHeight + neck + keySize.height

        // edge: -1 left screen edge (flat left), +1 right (flat right).
        let balloonLeftInKey: CGFloat = switch edge {
        case 1: keyWidth - balloonWidth
        case -1: 0
        default: (keyWidth - balloonWidth) / 2
        }
        let minX = min(0, balloonLeftInKey)
        let maxX = max(keyWidth, balloonLeftInKey + balloonWidth)
        frame = CGRect(x: minX, y: keySize.height - height, width: maxX - minX, height: height)

        let keyLeft = -minX
        let keyRight = keyLeft + keyWidth
        let balloonLeft = balloonLeftInKey - minX
        let balloonRight = balloonLeft + balloonWidth
        let radius: CGFloat = 13
        let keyRadius: CGFloat = 10.5
        // The waist is a symmetric S: it leaves the balloon side and arrives at
        // the key side with a vertical tangent at both ends, so the join reads
        // as one continuous sweep with no kink (the funny bulge came from the
        // old lopsided handles). `handle` is each control point's reach; equal
        // reach top and bottom keeps the S symmetric.
        let waistTop = balloonHeight
        let waistBottom = min(balloonHeight + neck + waistDrop, height - keyRadius)
        let handle = (waistBottom - waistTop) * 0.5

        let path = UIBezierPath()
        path.move(to: CGPoint(x: balloonLeft, y: radius))
        path.addQuadCurve(to: CGPoint(x: balloonLeft + radius, y: 0),
                          controlPoint: CGPoint(x: balloonLeft, y: 0))
        path.addLine(to: CGPoint(x: balloonRight - radius, y: 0))
        path.addQuadCurve(to: CGPoint(x: balloonRight, y: radius),
                          controlPoint: CGPoint(x: balloonRight, y: 0))
        if edge == 1 {
            // Flat screen-side: straight down, flush with the key edge.
            path.addLine(to: CGPoint(x: keyRight, y: height - keyRadius))
        } else {
            path.addLine(to: CGPoint(x: balloonRight, y: waistTop))
            path.addCurve(
                to: CGPoint(x: keyRight, y: waistBottom),
                controlPoint1: CGPoint(x: balloonRight, y: waistTop + handle),
                controlPoint2: CGPoint(x: keyRight, y: waistBottom - handle)
            )
            path.addLine(to: CGPoint(x: keyRight, y: height - keyRadius))
        }
        path.addQuadCurve(to: CGPoint(x: keyRight - keyRadius, y: height),
                          controlPoint: CGPoint(x: keyRight, y: height))
        path.addLine(to: CGPoint(x: keyLeft + keyRadius, y: height))
        path.addQuadCurve(to: CGPoint(x: keyLeft, y: height - keyRadius),
                          controlPoint: CGPoint(x: keyLeft, y: height))
        if edge == -1 {
            // Flat screen-side on the left.
            path.addLine(to: CGPoint(x: balloonLeft, y: radius))
        } else {
            path.addLine(to: CGPoint(x: keyLeft, y: waistBottom))
            path.addCurve(
                to: CGPoint(x: balloonLeft, y: waistTop),
                controlPoint1: CGPoint(x: keyLeft, y: waistBottom - handle),
                controlPoint2: CGPoint(x: balloonLeft, y: waistTop + handle)
            )
        }
        path.close()

        shape.path = path.cgPath
        shape.fillColor = (dark
            ? UIColor(red: 0.42, green: 0.42, blue: 0.44, alpha: 1)
            : keyColor).cgColor

        text.text = string
        text.textColor = dark ? .white : .black
        text.frame = CGRect(x: balloonLeft, y: glyphDrop, width: balloonWidth, height: balloonHeight)
    }
}
#endif
