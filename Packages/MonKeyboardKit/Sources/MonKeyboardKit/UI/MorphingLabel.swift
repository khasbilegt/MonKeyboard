#if canImport(UIKit)
import UIKit

/// A centred one-line label that changes words the way the system
/// suggestion bar does (studied frame by frame from a screen recording of
/// the iOS 26 English keyboard):
///
/// - Every letter is its own glyph and keeps its identity across changes.
///   Letters the old and new word share (see `WordMorph`) glide to their
///   place in the re-centred word on a critically damped spring — most of
///   the way in ~0.12 s, then a long gentle settle.
/// - Letters that go fade out one after another, from the far end in
///   toward the letters that stay, shrinking a little as they go.
/// - Letters that arrive grow out of the kept letter beside them and fade
///   in, nearest first.
/// - A change that lands mid-animation retargets every glyph from where it
///   is on screen, so rapid changes (a swipe preview) flow rather than jump.
///
/// Glyph positions come from Core Text's offsets for the whole word, so
/// kerning is exactly the one-label kerning.
final class MorphingLabel: UIView {

    var font: UIFont = .systemFont(ofSize: 18) {
        didSet { relayout() }
    }
    var textColor: UIColor = .black {
        didSet { (glyphs.map(\.view) + dying).forEach { $0.textColor = textColor } }
    }
    /// Like UILabel's: a long word shrinks to fit, down to this scale.
    var minimumScaleFactor: CGFloat = 0.6

    private(set) var text = ""

    // Timing, from the system bar's recording.
    /// Spring that carries glyphs to their places.
    static let moveDuration: TimeInterval = 0.4
    /// One leaving letter's fade, and the gap between successive ones.
    static let fadeOutDuration: TimeInterval = 0.12
    static let fadeOutStagger: TimeInterval = 0.02
    /// One arriving letter's fade-in, its start, and the gap between them.
    static let fadeInDuration: TimeInterval = 0.18
    static let fadeInDelay: TimeInterval = 0.04
    static let fadeInStagger: TimeInterval = 0.025
    /// Size a leaving letter shrinks to, and an arriving one grows from.
    private static let leaveScale: CGFloat = 0.7
    private static let arriveScale: CGFloat = 0.5

    private struct Glyph {
        let character: Character
        let view: UILabel
    }

    /// The current word's letters, in order.
    private var glyphs: [Glyph] = []
    /// Letters on their way out; removed when their fade ends.
    private var dying: [UILabel] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        // Only a word too long even at the smallest size reaches the edge.
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Adding a glyph marks this view for layout, and layout re-settles
    /// every glyph without animation — so only a real size change may do
    /// that, or each morph would be cancelled the moment it starts.
    private var laidOutSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        relayout()
    }

    func setText(_ newText: String, animated: Bool) {
        guard newText != text else { return }
        let oldText = text
        text = newText
        guard animated, window != nil, bounds.width > 0 else {
            replaceWithoutAnimation()
            return
        }
        morph(from: oldText)
    }

    // MARK: - Layout

    /// Where each letter of a word sits: centres, sizes and one scale.
    private struct Layout {
        let centers: [CGPoint]
        let sizes: [CGSize]
        let scale: CGFloat
    }

    private func layout(for text: String) -> Layout {
        let characters = Array(text)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.font: font])
        )
        var offsets: [CGFloat] = [0]
        var utf16 = 0
        for character in characters {
            utf16 += character.utf16.count
            offsets.append(CTLineGetOffsetForStringIndex(line, utf16, nil))
        }
        let width = offsets.last ?? 0
        let scale = width > bounds.width && width > 0
            ? max(bounds.width / width, minimumScaleFactor)
            : 1
        let left = bounds.midX - width * scale / 2
        let height = ceil(font.lineHeight)
        var centers: [CGPoint] = []
        var sizes: [CGSize] = []
        for index in characters.indices {
            let advance = offsets[index + 1] - offsets[index]
            centers.append(CGPoint(x: left + (offsets[index] + advance / 2) * scale, y: bounds.midY))
            // A little room either side: a glyph's ink can overhang its
            // advance, and UILabel centres the advance in its bounds.
            sizes.append(CGSize(width: ceil(advance) + 6, height: height))
        }
        return Layout(centers: centers, sizes: sizes, scale: scale)
    }

    private func place(_ view: UILabel, _ layout: Layout, _ index: Int) {
        view.bounds = CGRect(origin: .zero, size: layout.sizes[index])
        view.center = layout.centers[index]
        view.transform = CGAffineTransform(scaleX: layout.scale, y: layout.scale)
    }

    private func makeGlyph(_ character: Character) -> UILabel {
        let view = UILabel()
        view.text = String(character)
        view.font = font
        view.textColor = textColor
        view.textAlignment = .center
        addSubview(view)
        return view
    }

    /// Settle every glyph where it belongs, with no animation.
    private func relayout() {
        let layout = layout(for: text)
        for (index, glyph) in glyphs.enumerated() {
            glyph.view.layer.removeAllAnimations()
            glyph.view.font = font
            glyph.view.alpha = 1
            place(glyph.view, layout, index)
        }
    }

    private func replaceWithoutAnimation() {
        (glyphs.map(\.view) + dying).forEach { $0.removeFromSuperview() }
        dying = []
        glyphs = Array(text).map { Glyph(character: $0, view: makeGlyph($0)) }
        relayout()
    }

    // MARK: - Morph

    private func morph(from oldText: String) {
        let old = glyphs
        let characters = Array(text)
        let target = layout(for: text)
        let pieces = WordMorph(from: oldText, to: text).pieces
        var next = [Glyph?](repeating: nil, count: characters.count)

        // Shared letters keep their glyphs and glide — from wherever they
        // are on screen right now — to their new places.
        for piece in pieces {
            guard case let .keep(oldRange, newRange) = piece else { continue }
            for (o, n) in zip(oldRange, newRange) {
                next[n] = old[o]
                let view = old[o].view
                spring {
                    self.place(view, target, n)
                    view.alpha = 1
                }
            }
        }

        for (index, piece) in pieces.enumerated() {
            let side = keptSide(of: index, in: pieces)
            switch piece {
            case .keep:
                continue
            case let .remove(range):
                // Far end first: from away from the kept letters in toward
                // them. They travel with the kept letter they sat beside.
                let order = side == .before ? Array(range.reversed()) : Array(range)
                let shift = neighbourShift(of: index, in: pieces, old: old, target: target)
                for (rank, o) in order.enumerated() {
                    leave(old[o].view, shift: shift, delay: Double(rank) * Self.fadeOutStagger)
                }
            case let .insert(range):
                // Nearest the kept letters first, growing outward from them.
                let order = side == .after ? Array(range.reversed()) : Array(range)
                let anchor: CGPoint? = switch side {
                case .before: target.centers[range.lowerBound - 1]
                case .after: target.centers[range.upperBound]
                case .none: nil
                }
                for (rank, n) in order.enumerated() {
                    let view = makeGlyph(characters[n])
                    next[n] = Glyph(character: characters[n], view: view)
                    arrive(view, at: n, in: target, from: anchor,
                           delay: Self.fadeInDelay + Double(rank) * Self.fadeInStagger)
                }
            }
        }
        glyphs = next.compactMap { $0 }
    }

    private enum Side { case before, after, none }

    /// Which side of a changed run the nearest kept letters are on.
    private func keptSide(of index: Int, in pieces: [WordMorph.Piece]) -> Side {
        if pieces[..<index].contains(where: \.isKeep) { return .before }
        if pieces[(index + 1)...].contains(where: \.isKeep) { return .after }
        return .none
    }

    /// How far the kept letter next to a removed run travels.
    private func neighbourShift(
        of index: Int, in pieces: [WordMorph.Piece], old: [Glyph], target: Layout
    ) -> CGFloat {
        let neighbours = [index - 1, index + 1].filter { pieces.indices.contains($0) }
        for neighbour in neighbours {
            guard case let .keep(oldRange, newRange) = pieces[neighbour] else { continue }
            let (o, n) = neighbour < index
                ? (oldRange.upperBound - 1, newRange.upperBound - 1)
                : (oldRange.lowerBound, newRange.lowerBound)
            return target.centers[n].x - old[o].view.center.x
        }
        return 0
    }

    private func leave(_ view: UILabel, shift: CGFloat, delay: TimeInterval) {
        dying.append(view)
        let scale = view.transform.a * Self.leaveScale
        let center = CGPoint(x: view.center.x + shift, y: view.center.y)
        spring { view.center = center }
        UIView.animate(
            withDuration: Self.fadeOutDuration, delay: delay,
            options: [.curveEaseIn, .allowUserInteraction, .beginFromCurrentState],
            animations: {
                view.alpha = 0
                view.transform = CGAffineTransform(scaleX: scale, y: scale)
            },
            completion: { [weak self, weak view] _ in
                guard let self, let view else { return }
                view.removeFromSuperview()
                self.dying.removeAll { $0 === view }
            }
        )
    }

    private func arrive(
        _ view: UILabel, at index: Int, in target: Layout, from anchor: CGPoint?, delay: TimeInterval
    ) {
        place(view, target, index)
        let end = view.center
        if let anchor { view.center = anchor }
        view.alpha = 0
        let small = target.scale * Self.arriveScale
        view.transform = CGAffineTransform(scaleX: small, y: small)
        spring {
            view.center = end
            view.transform = CGAffineTransform(scaleX: target.scale, y: target.scale)
        }
        UIView.animate(
            withDuration: Self.fadeInDuration, delay: delay,
            options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState]
        ) {
            view.alpha = 1
        }
    }

    /// Critically damped: a fast start and a long, gentle settle.
    private func spring(_ animations: @escaping () -> Void) {
        UIView.animate(
            withDuration: Self.moveDuration, delay: 0,
            usingSpringWithDamping: 1, initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: animations
        )
    }
}

private extension WordMorph.Piece {
    var isKeep: Bool {
        if case .keep = self { return true }
        return false
    }
}
#endif
