#if canImport(UIKit)
import UIKit

/// The comet trail behind a swiping finger: thickest and most opaque at the
/// finger, tapering and fading toward the tail, with the tail dissolving on a
/// timer so the trail follows rather than accumulates.
///
/// Each sample's width and opacity come from its OWN age, not from its position
/// in the surviving array. An index ramp renormalises the profile over whatever
/// samples are left, so trimming the tail thins every point ahead of it too and
/// the trail reads as one stroke shrinking in place. Ageing each sample instead
/// pins the profile to the path: a point holds its width until the tail front
/// reaches it and drops it, so the trail runs forward into the finger the way
/// the system keyboard's does. The same mechanism covers the lift — see
/// `finish()`.
///
/// Drawn with `draw(_:)` rather than a `CAShapeLayer` because a shape layer has
/// a single `lineWidth` and so cannot taper. See `draw(_:)` for why it is one
/// filled ribbon and not a stroke per segment.
///
/// The view never takes touches (`isUserInteractionEnabled = false`) and sits
/// above `KeyboardView`'s veil, so it does not affect the extension's
/// transparent-pixel touch forwarding — the composited pixels keep the veil's
/// alpha underneath.
final class SwipeTrailView: UIView {

    var style = SwipeTrailStyle() { didSet { setNeedsDisplay() } }
    var color: UIColor = .systemBlue

    private var samples: [(point: CGPoint, time: CFTimeInterval)] = []
    /// Set when the finger lifts, and the clock the trail ages against from
    /// then on: the shape freezes and only the window closes over it.
    private var liftedAt: CFTimeInterval?
    private var displayLink: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func append(_ point: CGPoint) {
        liftedAt = nil
        add(point, at: CACurrentMediaTime())
        trim()
        setNeedsDisplay()
        startDecay()
    }

    /// Lay down travel that has already happened — the moves that armed the
    /// swipe. Their timestamps are spread back over the time they really took,
    /// so the replayed run tapers like a live one instead of landing as one
    /// uniform slab that then thins all at once.
    func prime(_ points: [CGPoint], since start: CFTimeInterval) {
        reset()
        guard !points.isEmpty else { return }
        let now = CACurrentMediaTime()
        let span = min(max(now - start, 0), style.lifetime)
        let step = points.count > 1 ? span / CFTimeInterval(points.count - 1) : 0
        for (index, point) in points.enumerated() {
            add(point, at: now - span + step * CFTimeInterval(index))
        }
        trim()
        setNeedsDisplay()
        startDecay()
    }

    /// Run the trail out — used when the finger lifts. The window closes to
    /// nothing over `fadeDuration`, which sweeps the tail forward along the
    /// path into the head instead of dimming the whole ribbon where it lies.
    func finish() {
        guard !samples.isEmpty else { return reset() }
        liftedAt = CACurrentMediaTime()
        startDecay()
    }

    func reset() {
        stopDecay()
        samples.removeAll()
        liftedAt = nil
        setNeedsDisplay()
    }

    /// The tail must keep dissolving even while the finger holds still, which is
    /// what makes it read as a trail rather than a drawn line. On a display link
    /// rather than a timer because the lift retraction is short enough that 30Hz
    /// steps in it are visible.
    private func startDecay() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(stepDecay))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDecay() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func stepDecay() {
        trim()
        setNeedsDisplay()
        if samples.isEmpty {
            stopDecay()
            liftedAt = nil
        }
    }

    private func add(_ point: CGPoint, at time: CFTimeInterval) {
        samples.append((point, time))
    }

    /// How far back in time the trail reaches. Constant while the finger is
    /// down; after the lift it closes linearly to zero, and because the shape is
    /// frozen at `liftedAt` the head is what it closes onto.
    private func window(_ retraction: CGFloat) -> CFTimeInterval {
        style.lifetime * CFTimeInterval(1 - retraction)
    }

    /// 0 while the finger is down, 1 once the post-lift retraction is done.
    /// `retractionCurve` shapes the run between the two — see the style.
    private func retraction(at now: CFTimeInterval) -> CGFloat {
        guard let liftedAt else { return 0 }
        guard style.fadeDuration > 0 else { return 1 }
        let elapsed = min(max((now - liftedAt) / style.fadeDuration, 0), 1)
        let curve = max(Double(style.retractionCurve), 0.05)
        return CGFloat(pow(elapsed, curve))
    }

    private func trim() {
        let now = CACurrentMediaTime()
        let cutoff = (liftedAt ?? now) - window(retraction(at: now))
        guard let keep = samples.firstIndex(where: { $0.time >= cutoff }) else {
            return samples.removeAll()
        }
        if keep > 0 { samples.removeFirst(keep) }
    }

    /// The trail as points paired with their taper position — 0 at the tail
    /// front, 1 at the finger. Consecutive duplicates are dropped: a zero-length
    /// step has no direction, so it cannot produce an edge normal.
    private func profile(clock: CFTimeInterval, window: CFTimeInterval) -> [(point: CGPoint, ramp: CGFloat)] {
        var out: [(point: CGPoint, ramp: CGFloat)] = []
        out.reserveCapacity(samples.count)
        for sample in samples {
            if let last = out.last, abs(last.point.x - sample.point.x) < 0.01,
               abs(last.point.y - sample.point.y) < 0.01 { continue }
            let age = clock - sample.time
            let ramp = CGFloat(min(max(1 - age / window, 0), 1))
            out.append((sample.point, ramp))
        }
        return out
    }

    /// Drawn as ONE filled ribbon, not as a stroke per segment.
    ///
    /// Stroking each segment separately with round caps is what produced the
    /// beads-on-a-string look: every sample got a cap, adjacent caps overlapped,
    /// and because the colour is semi-transparent each overlap composited darker
    /// than its surroundings — a visible dot at every touch sample. Building the
    /// outline once and filling it once means no pixel is painted twice, so the
    /// taper reads as a single continuous brush.
    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let now = CACurrentMediaTime()
        let retracted = retraction(at: now)
        let reach = window(retracted)
        guard reach > 0 else { return }
        let points = profile(clock: liftedAt ?? now, window: reach)
        guard let head = points.last else { return }
        let last = points.count - 1

        // Opacity stays put — it's ramp-only, same as while the finger is
        // down. Retraction is expressed as size instead: `shrink` scales the
        // whole taper toward zero at the same rate `window` scales the reach
        // toward zero, so the ribbon's length and its thickness hit zero on
        // the same frame. That's what makes the tip visibly shrink and the
        // short remaining tail read as catching up with it, rather than the
        // still-long ribbon just dimming out in place.
        func opacity(_ ramp: CGFloat) -> CGFloat {
            style.tailAlpha + (style.headAlpha - style.tailAlpha) * ramp
        }
        let shrink = 1 - retracted
        func width(_ ramp: CGFloat) -> CGFloat {
            let tailW = style.tailWidth * shrink
            let headW = style.headWidth * shrink
            return tailW + (headW - tailW) * ramp
        }

        if last > 0 {
            var leftEdge: [CGPoint] = []
            var rightEdge: [CGPoint] = []
            leftEdge.reserveCapacity(points.count)
            rightEdge.reserveCapacity(points.count)
            for index in 0...last {
                let half = width(points[index].ramp) / 2
                // Central difference, so the normal follows the curve rather
                // than the individual segment.
                let before = points[max(index - 1, 0)].point
                let after = points[min(index + 1, last)].point
                var dx = after.x - before.x
                var dy = after.y - before.y
                let length = (dx * dx + dy * dy).squareRoot()
                if length < 0.0001 { dx = 1; dy = 0 } else { dx /= length; dy /= length }
                let offsetX = -dy * half
                let offsetY = dx * half
                leftEdge.append(CGPoint(x: points[index].point.x + offsetX,
                                        y: points[index].point.y + offsetY))
                rightEdge.append(CGPoint(x: points[index].point.x - offsetX,
                                         y: points[index].point.y - offsetY))
            }

            let ribbon = CGMutablePath()
            ribbon.move(to: leftEdge[0])
            for index in 1...last { ribbon.addLine(to: leftEdge[index]) }
            for index in stride(from: last, through: 0, by: -1) {
                ribbon.addLine(to: rightEdge[index])
            }
            ribbon.closeSubpath()

            // The alpha ramp comes from a single gradient clipped to the ribbon,
            // so the fade costs no extra passes over the same pixels. A stroke
            // that loops back on itself can put both ends in the same place,
            // leaving the gradient no axis to run along — flat fill then.
            context.saveGState()
            context.addPath(ribbon)
            context.clip()
            let tailEnd = points[0].point
            let colors = [color.withAlphaComponent(opacity(points[0].ramp)).cgColor,
                          color.withAlphaComponent(opacity(head.ramp)).cgColor] as CFArray
            if hypot(head.point.x - tailEnd.x, head.point.y - tailEnd.y) < 1 {
                context.setFillColor(color.withAlphaComponent(opacity(head.ramp)).cgColor)
                context.fill(rect)
            } else if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                                colors: colors, locations: [0, 1]) {
                context.drawLinearGradient(
                    gradient, start: tailEnd, end: head.point,
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
            context.restoreGState()

            // A round cap at the tail too, mirroring the finger end below —
            // otherwise the trailing edge is a flat cut across the ribbon's
            // width, which reads as a squared-off stub instead of a brush
            // tapering to nothing. Skipped in the coincident-points branch
            // above: there the tail cap would land on the same spot as the
            // head circle drawn below and double-composite into a dark seam.
            let tailDiameter = width(points[0].ramp)
            if tailDiameter > 0, hypot(head.point.x - tailEnd.x, head.point.y - tailEnd.y) >= 1 {
                context.setFillColor(color.withAlphaComponent(opacity(points[0].ramp)).cgColor)
                context.fillEllipse(in: CGRect(
                    x: tailEnd.x - tailDiameter / 2, y: tailEnd.y - tailDiameter / 2,
                    width: tailDiameter, height: tailDiameter
                ))
            }
        }

        // A round tip at the finger, so the brush ends in a point rather than a
        // flat cut. Drawn once, outside the ribbon, so it cannot double-blend.
        let diameter = width(head.ramp)
        context.setFillColor(color.withAlphaComponent(opacity(head.ramp)).cgColor)
        context.fillEllipse(in: CGRect(
            x: head.point.x - diameter / 2, y: head.point.y - diameter / 2,
            width: diameter, height: diameter
        ))
    }
}
#endif
