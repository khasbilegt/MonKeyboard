#if canImport(UIKit)
import UIKit

/// What rises above a pressed key: a tile with the character enlarged, or,
/// once the key is held, a strip of the characters it hides.
///
/// Every number was measured on the iOS 27 system Mongolian keyboard, dark and
/// light (docs/parity-punchlist.md). Its tile is glass; over a keyboard glass
/// comes out as one even vertical gradient, which is drawn here directly.
final class KeyCalloutView: UIView {

    /// The tile over a pressed key, and the strip, above the keycap's top.
    static let gap: CGFloat = 3
    private static let tileHeight: CGFloat = 65.7
    /// The tile is this much wider than its key.
    private static let tileOverhang: CGFloat = 24.2
    private static let tileRadius: CGFloat = 14.5
    /// Enlarged character against the keycap's, and its baseline above the
    /// tile's bottom edge.
    private static let tileScale: CGFloat = 1.52
    private static let tileBaseline: CGFloat = 19.3

    private static let stripHeight: CGFloat = 67.3
    private static let stripPadding: CGFloat = 10
    /// An option is this much wider than the key held.
    private static let optionOverhang: CGFloat = 4.1
    private static let stripRadius: CGFloat = 20
    private static let stripScale: CGFloat = 0.9
    private static let stripBaseline: CGFloat = 26.3

    static func optionPitch(keyWidth: CGFloat) -> CGFloat { keyWidth + optionOverhang }

    private let gradient = CAGradientLayer()
    private let highlight = UIView()
    private var labels: [UILabel] = []
    private var optionFrames: [CGRect] = []
    private var dark = false

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerCurve = .continuous
        gradient.cornerCurve = .continuous
        highlight.layer.cornerCurve = .continuous
        layer.addSublayer(gradient)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.13
        layer.shadowRadius = 9
        layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(highlight)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The pressed key's character. `key` is the keycap and `width` the
    /// keyboard, both in the superview's coordinates starting at the
    /// keyboard's left edge; `rise` is the room above the keycap.
    func showTile(_ text: String, font: UIFont, key: CGRect, width: CGFloat, rise: CGFloat, dark: Bool) {
        let height = min(Self.tileHeight, rise - Self.gap)
        place(width: key.width + Self.tileOverhang, height: height, radius: Self.tileRadius,
              centredOn: key.midX, above: key.minY, within: width, dark: dark)
        highlight.isHidden = true
        optionFrames = []
        setLabels([text])
        // The top row has less room than the tile needs, and nothing can be
        // drawn above the keyboard's window: the character shrinks a little
        // and sits in the middle.
        let compressed = height < Self.tileHeight - 1
        let scale = compressed ? min(Self.tileScale, height / 26) : Self.tileScale
        setText(labels[0], font: font, scale: scale, dark: dark, frame: bounds,
                baseline: compressed ? height / 2 + font.pointSize * scale * 0.33 : height - Self.tileBaseline)
    }

    /// The characters under a held key, `selected` lit. The strip puts that
    /// option over the key and moves inwards where it would leave the screen.
    func showOptions(_ options: [String], selected: Int, font: UIFont, key: CGRect,
                     width: CGFloat, rise: CGFloat, dark: Bool) {
        let height = min(Self.stripHeight, rise - Self.gap)
        let padding = Self.stripPadding * height / Self.stripHeight
        let pitch = min(Self.optionPitch(keyWidth: key.width), (width - 2 * padding) / CGFloat(options.count))
        let total = pitch * CGFloat(options.count) + 2 * padding
        let radius = Self.stripRadius * height / Self.stripHeight
        place(width: total, height: height, radius: radius,
              centredOn: key.midX - (CGFloat(selected) + 0.5) * pitch - padding + total / 2,
              above: key.minY, within: width, dark: dark)
        setLabels(options)
        optionFrames = options.indices.map {
            CGRect(x: padding + CGFloat($0) * pitch, y: padding, width: pitch, height: height - 2 * padding)
        }
        let baseline = height < Self.stripHeight - 1
            ? height / 2 + font.pointSize * Self.stripScale * 0.35 : height - Self.stripBaseline
        for (label, frame) in zip(labels, optionFrames) {
            setText(label, font: font, scale: Self.stripScale, dark: dark,
                    frame: CGRect(x: frame.minX, y: 0, width: pitch, height: height), baseline: baseline)
        }
        highlight.isHidden = false
        highlight.layer.cornerRadius = radius / 2
        highlight.backgroundColor = dark
            ? UIColor(red: 0.85, green: 0.85, blue: 0.95, alpha: 0.10) : UIColor(white: 229 / 255, alpha: 1)
        select(selected)
    }

    /// The lit option, in this view's coordinates.
    var selectedFrame: CGRect { highlight.frame }

    func select(_ index: Int) {
        guard optionFrames.indices.contains(index) else { return }
        highlight.frame = optionFrames[index]
    }

    private func place(width: CGFloat, height: CGFloat, radius: CGFloat, centredOn x: CGFloat,
                       above y: CGFloat, within limit: CGFloat, dark: Bool) {
        let left = min(max(x - width / 2, 0), max(limit - width, 0))
        frame = CGRect(x: left, y: y - Self.gap - height, width: width, height: height)
        self.dark = dark
        // Corner radii past half the height would fold the shape over.
        let radius = min(radius, height / 2)
        layer.cornerRadius = radius
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        gradient.cornerRadius = radius
        gradient.colors = (dark ? [75, 84, 91] : [255, 255, 255] as [CGFloat])
            .map { UIColor(white: $0 / 255, alpha: 1).cgColor }
        CATransaction.commit()
    }

    private func setLabels(_ texts: [String]) {
        while labels.count < texts.count {
            let label = UILabel()
            label.textAlignment = .center
            addSubview(label)
            labels.append(label)
        }
        for (index, label) in labels.enumerated() {
            label.isHidden = index >= texts.count
            if index < texts.count { label.text = texts[index] }
        }
    }

    private func setText(_ label: UILabel, font: UIFont, scale: CGFloat, dark: Bool,
                         frame: CGRect, baseline: CGFloat) {
        label.font = font.withSize(font.pointSize * scale)
        label.textColor = dark ? .white : .black
        label.frame = CGRect(x: frame.minX, y: baseline - label.font.ascender,
                             width: frame.width, height: label.font.lineHeight)
    }
}

/// The grinning face on the system's emoji key, solid in dark and in line in
/// light. SF Symbols has no such face, so it is drawn here, 19 pt across.
enum EmojiKeyIcon {
    @MainActor static let solid = draw(solid: true)
    @MainActor static let line = draw(solid: false)

    @MainActor private static func draw(solid: Bool) -> UIImage {
        // Taller below the face: the system's sits 0.7 pt above centre.
        let size = CGSize(width: 20, height: 21.4)
        return UIGraphicsImageRenderer(size: size).image { context in
            let c = context.cgContext
            c.translateBy(x: 10, y: 10)
            UIColor.black.set()
            if solid {
                UIBezierPath(ovalIn: CGRect(x: -9.5, y: -9.5, width: 19, height: 19)).fill()
            } else {
                let ring = UIBezierPath(ovalIn: CGRect(x: -8.72, y: -8.72, width: 17.44, height: 17.44))
                ring.lineWidth = 1.56
                ring.stroke()
            }
            let face = UIBezierPath()
            for x in [-2.87, 2.82] {
                face.append(UIBezierPath(ovalIn: CGRect(x: x - 1.17, y: -3.45, width: 2.34, height: 2.7)))
            }
            let mouth = UIBezierPath()
            mouth.move(to: CGPoint(x: -5.9, y: 0.85))
            mouth.addQuadCurve(to: CGPoint(x: 5.9, y: 0.85), controlPoint: CGPoint(x: 0, y: 2.75))
            mouth.addCurve(to: CGPoint(x: 0, y: 6.25), controlPoint1: CGPoint(x: 5.6, y: 4.1),
                           controlPoint2: CGPoint(x: 3.1, y: 6.25))
            mouth.addCurve(to: CGPoint(x: -5.9, y: 0.85), controlPoint1: CGPoint(x: -3.1, y: 6.25),
                           controlPoint2: CGPoint(x: -5.6, y: 4.1))
            mouth.close()
            mouth.lineWidth = 0.6
            mouth.lineJoinStyle = .round
            let teeth = UIBezierPath()
            teeth.move(to: CGPoint(x: -5.1, y: 1.75))
            teeth.addQuadCurve(to: CGPoint(x: 5.1, y: 1.75), controlPoint: CGPoint(x: 0, y: 3.15))
            teeth.addQuadCurve(to: CGPoint(x: 4.4, y: 2.95), controlPoint: CGPoint(x: 4.9, y: 2.75))
            teeth.addQuadCurve(to: CGPoint(x: -4.4, y: 2.95), controlPoint: CGPoint(x: 0, y: 4.2))
            teeth.addQuadCurve(to: CGPoint(x: -5.1, y: 1.75), controlPoint: CGPoint(x: -4.9, y: 2.75))
            teeth.close()
            c.setBlendMode(solid ? .clear : .normal)
            face.fill()
            mouth.fill()
            mouth.stroke()
            c.setBlendMode(solid ? .normal : .clear)
            teeth.fill()
        }.withRenderingMode(.alwaysTemplate)
    }
}
#endif
