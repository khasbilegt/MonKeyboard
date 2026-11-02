#if canImport(UIKit)
import UIKit

/// A centred one-line label that changes words the way the system
/// suggestion bar does: the letters both words share (see `WordMorph`) stay
/// on screen and glide to where they sit in the new, re-centred word, while
/// the letters that differ fade out and in alongside them.
///
/// At rest it is one label holding the whole word. During a change it draws
/// the word as pieces, each placed at the offset Core Text gives that letter
/// inside the whole line, so kerning is the same in both states and nothing
/// jumps when the pieces are swapped back for the single label.
final class MorphingLabel: UIView {

    var font: UIFont = .systemFont(ofSize: 18) {
        didSet { relayoutResting() }
    }
    var textColor: UIColor = .black {
        didSet {
            resting.textColor = textColor
            pieces.forEach { $0.textColor = textColor }
        }
    }
    /// Like UILabel's: a long word shrinks to fit, down to this scale.
    var minimumScaleFactor: CGFloat = 0.6

    private(set) var text = ""

    static let duration: TimeInterval = 0.22

    private let resting = UILabel()
    private var pieces: [UILabel] = []
    /// Bumped by every change, so a superseded animation's completion does
    /// not tear down its successor.
    private var generation = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        resting.lineBreakMode = .byTruncatingTail
        addSubview(resting)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        relayoutResting()
    }

    func setText(_ newText: String, animated: Bool) {
        guard newText != text else { return }
        let oldText = text
        text = newText
        generation += 1
        clearPieces()

        guard animated, window != nil, bounds.width > 0,
              let from = Line(oldText, font: font, minimumScale: minimumScaleFactor, in: bounds),
              let to = Line(newText, font: font, minimumScale: minimumScaleFactor, in: bounds)
        else {
            // A word too long to show whole (it truncates) just swaps.
            relayoutResting()
            return
        }
        morph(from: from, to: to)
    }

    // MARK: - Resting state

    private func relayoutResting() {
        guard pieces.isEmpty else { return }
        resting.isHidden = false
        resting.text = text
        resting.textColor = textColor
        if let line = Line(text, font: font, minimumScale: minimumScaleFactor, in: bounds) {
            resting.font = line.font
            resting.frame = line.frame(for: 0..<line.count, in: bounds)
        } else {
            // Wider than even the smallest size: truncate like UILabel.
            resting.font = font.withSize(font.pointSize * minimumScaleFactor)
            resting.textAlignment = .center
            resting.frame = bounds
        }
    }

    private func clearPieces() {
        pieces.forEach { $0.removeFromSuperview() }
        pieces = []
        layer.removeAllAnimations()
    }

    // MARK: - Morph

    private func morph(from: Line, to: Line) {
        let morph = WordMorph(from: from.text, to: to.text)
        resting.isHidden = true

        // How far each kept run travels; a changed piece moves with the
        // nearest kept run before it (or after it), so it stays attached to
        // the letters it sits beside.
        let keepShifts: [CGFloat?] = morph.pieces.map { piece in
            guard case let .keep(old, new) = piece else { return nil }
            return to.x(at: new.lowerBound, in: bounds) - from.x(at: old.lowerBound, in: bounds)
        }
        let shifts: [CGFloat] = keepShifts.indices.map { index in
            if let own = keepShifts[index] { return own }
            let before = keepShifts[..<index].compactMap { $0 }.last
            let after = keepShifts[(index + 1)...].compactMap { $0 }.first
            return before ?? after ?? 0
        }

        // Moves run the whole morph; letters that go fade out over its first
        // 40 % and letters that arrive fade in over its second half, once the
        // kept letters have mostly made room — so nothing sits on top of
        // anything else at full strength.
        var animations: [() -> Void] = []
        var fadesOut: [() -> Void] = []
        var fadesIn: [() -> Void] = []
        for (piece, shift) in zip(morph.pieces, shifts) {
            switch piece {
            case let .keep(old, new):
                let label = makePiece(to, new)
                // Starts where the old letters were, at the old size.
                let start = from.frame(for: old, in: bounds)
                let end = label.frame
                let scale = from.font.pointSize / to.font.pointSize
                label.transform = CGAffineTransform(
                    translationX: start.minX - end.minX + (end.width * (scale - 1)) / 2,
                    y: start.midY - end.midY
                ).scaledBy(x: scale, y: scale)
                animations.append { label.transform = .identity }
            case let .remove(old):
                let label = makePiece(from, old)
                animations.append { label.transform = CGAffineTransform(translationX: shift, y: 0) }
                fadesOut.append { label.alpha = 0 }
            case let .insert(new):
                let label = makePiece(to, new)
                label.alpha = 0
                label.transform = CGAffineTransform(translationX: -shift, y: 0)
                animations.append { label.transform = .identity }
                fadesIn.append { label.alpha = 1 }
            }
        }

        let options: UIView.AnimationOptions = [.allowUserInteraction, .beginFromCurrentState]
        UIView.animate(withDuration: Self.duration * 0.4, delay: 0,
                       options: options.union(.curveEaseIn),
                       animations: { fadesOut.forEach { $0() } })
        UIView.animate(withDuration: Self.duration * 0.55, delay: Self.duration * 0.45,
                       options: options.union(.curveEaseOut),
                       animations: { fadesIn.forEach { $0() } })
        let generation = generation
        UIView.animate(
            withDuration: Self.duration, delay: 0,
            // Fast start, gentle settle: kept letters have all but arrived by
            // the time new ones fade in beside them.
            options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState],
            animations: { animations.forEach { $0() } },
            completion: { [weak self] _ in
                guard let self, self.generation == generation else { return }
                self.clearPieces()
                self.relayoutResting()
            }
        )
    }

    private func makePiece(_ line: Line, _ range: Range<Int>) -> UILabel {
        let label = UILabel()
        label.font = line.font
        label.textColor = textColor
        label.text = line.substring(range)
        label.frame = line.frame(for: range, in: bounds)
        addSubview(label)
        pieces.append(label)
        return label
    }

    /// One word laid out centred in the label at the size it is shown.
    private struct Line {
        let text: String
        let font: UIFont
        let count: Int
        /// x of each letter boundary (count + 1 values), from Core Text.
        let offsets: [CGFloat]
        private let characters: [Character]

        init?(_ text: String, font base: UIFont, minimumScale: CGFloat, in bounds: CGRect) {
            self.text = text
            characters = Array(text)
            count = characters.count
            var font = base
            var width = Self.width(text, font)
            if width > bounds.width, width > 0 {
                let size = max(base.pointSize * bounds.width / width, base.pointSize * minimumScale)
                font = base.withSize(floor(size * 2) / 2)
                width = Self.width(text, font)
                if width > bounds.width { return nil }
            }
            self.font = font
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: text, attributes: [.font: font])
            )
            var utf16 = 0
            var offsets: [CGFloat] = [0]
            for character in characters {
                utf16 += character.utf16.count
                offsets.append(CTLineGetOffsetForStringIndex(line, utf16, nil))
            }
            self.offsets = offsets
        }

        private static func width(_ text: String, _ font: UIFont) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: font]).width)
        }

        func substring(_ range: Range<Int>) -> String {
            String(characters[range])
        }

        func x(at index: Int, in bounds: CGRect) -> CGFloat {
            (bounds.width - offsets[count]) / 2 + offsets[index]
        }

        func frame(for range: Range<Int>, in bounds: CGRect) -> CGRect {
            let height = ceil(font.lineHeight)
            let width = ceil((substring(range) as NSString).size(withAttributes: [.font: font]).width)
            return CGRect(
                x: x(at: range.lowerBound, in: bounds),
                y: (bounds.height - height) / 2,
                width: width, height: height
            )
        }
    }
}
#endif
