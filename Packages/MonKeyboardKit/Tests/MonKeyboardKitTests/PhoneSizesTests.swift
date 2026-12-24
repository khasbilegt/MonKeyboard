#if canImport(UIKit)
import Testing
import UIKit
@testable import MonKeyboardKit

/// Where the keys stand on each phone, against the system Mongolian keyboard
/// measured in the iOS 27.2 simulator (2026-12-23). UIKit, so simulator only
/// (see EmojiSearchLayoutTests).
@MainActor
@Suite struct PhoneSizesTests {

    /// A phone with a home indicator, and the tops of the system's four rows.
    struct Phone: CustomTestStringConvertible, Sendable {
        let name: String, width: CGFloat, height: CGFloat, rows: [CGFloat], key: CGFloat
        var nativeScale: CGFloat = 3
        var testDescription: String { name }
    }

    nonisolated static let phones = [
        Phone(name: "13 mini", width: 375, height: 812, rows: [527.7, 583.7, 639.7, 695.7], key: 45, nativeScale: 2.88),
        Phone(name: "11 Pro", width: 375, height: 812, rows: [536, 590, 644, 698], key: 43),
        Phone(name: "14", width: 390, height: 844, rows: [568, 622, 676, 730], key: 43),
        Phone(name: "15 Pro", width: 393, height: 852, rows: [576, 630, 684, 738], key: 43),
        Phone(name: "17", width: 402, height: 874, rows: [598, 652, 706, 760], key: 43),
        Phone(name: "11", width: 414, height: 896, rows: [601, 657, 713, 769], key: 45),
        Phone(name: "Air", width: 420, height: 912, rows: [617, 673, 729, 785], key: 45),
        Phone(name: "15 Plus", width: 430, height: 932, rows: [637, 693, 749, 805], key: 45),
        Phone(name: "17 Pro Max", width: 440, height: 956, rows: [661, 717, 773, 829], key: 45),
    ]

    private func board(_ phone: Phone) -> (KeyboardView, KeyboardMetrics) {
        let metrics = KeyboardMetrics.forWidth(phone.width, screenLength: phone.height, nativeScale: phone.nativeScale)
        let view = KeyboardView(frame: CGRect(x: 0, y: 0, width: phone.width, height: metrics.keyboardHeight))
        view.fixedMetrics = metrics
        view.update(layer: .letters, shift: .lowercase)
        view.layoutIfNeeded()
        return (view, metrics)
    }

    private func key(_ action: Key.Action, in view: KeyboardView) -> KeyView {
        view.subviews.compactMap { $0 as? KeyView }.first { $0.key.action == action }!
    }

    /// Our rows' boundaries, as touched, are the system's to within a point.
    @Test(arguments: phones)
    func rowsAreTouchedWhereTheSystemsAre(phone: Phone) {
        let (view, metrics) = board(phone)
        // iOS ends the window 75 pt above the bottom of the screen.
        let top = phone.height - 75 - metrics.keyboardHeight
        #expect(metrics.rowHeight == phone.key)
        for (letter, system) in zip([Key.Action.input("ү"), .input("й"), .input("я"), .space], phone.rows) {
            guard let row = view.subviews.compactMap({ $0 as? KeyView }).first(where: { $0.key.action == letter })
            else { continue }
            // The keycap; the tiles of the outer rows reach the edges.
            let cap = top + row.frame.minY + row.visualInsets.top + metrics.rowTouchShift
            #expect(abs(cap - system) <= 1, "\(phone.name): row at \(cap), system's at \(system)")
        }
    }

    @Test func homeButtonPhonesAndLandscapeKeepTheirSizes() {
        let se = KeyboardMetrics.forWidth(375, screenLength: 667)
        #expect(se.rowHeight == 43 && se.rowTouchShift == 0 && se.keyboardHeight == 243)
        let landscape = KeyboardMetrics.forWidth(852, screenLength: 852)
        #expect(landscape.rowTouchShift == 0)
        // A phone-wide window on an iPad is not a phone.
        #expect(KeyboardMetrics.forWidth(375, screenLength: 1210).rowTouchShift == 0)
    }

    @Test func theEmojiPanelStands74PointsOverTheLetters() {
        #expect(KeyboardMetrics.forWidth(393, screenLength: 852).emojiPanelHeight == 317)
        #expect(KeyboardMetrics.forWidth(440, screenLength: 956).emojiPanelHeight == 332)
    }

    // MARK: The touch shift

    private final class Finger: UITouch {
        var point = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { point }
    }

    private func typed(at point: CGPoint, on view: KeyboardView) -> Key.Action? {
        var typed: Key.Action?
        view.onKey = { typed = $0.action }
        let finger = Finger()
        finger.point = point
        view.touchesBegan([finger], with: nil)
        view.touchesEnded([finger], with: nil)
        return typed
    }

    @Test func aTapJustUnderARowIsStillThatRow() {
        let (view, metrics) = board(Self.phones[3])
        let letter = key(.input("м"), in: view), space = key(.space, in: view)
        let boundary = space.frame.minY, x = letter.frame.midX
        #expect(metrics.rowTouchShift == 4)
        #expect(typed(at: CGPoint(x: x, y: boundary + 3), on: view) == .input("м"))
        #expect(typed(at: CGPoint(x: x, y: boundary + 5), on: view) == .space)
        #expect(typed(at: CGPoint(x: x, y: view.bounds.maxY - 0.5), on: view) == .space)
    }

    /// The swipe decoder and the learned touch offset both read the frames.
    @Test func theShiftMovesNoKey() {
        let (view, _) = board(Self.phones[3])
        let before = view.subviews.compactMap { $0 as? KeyView }.map(\.frame)
        view.fixedMetrics?.rowTouchShift = 0
        view.layoutIfNeeded()
        #expect(view.subviews.compactMap { $0 as? KeyView }.map(\.frame) == before)
    }

    // MARK: The raised space bar

    /// The drawn keycaps, in the keyboard's coordinates.
    private func caps(_ view: KeyboardView) -> [CGRect] {
        view.subviews.compactMap { $0 as? KeyView }.map(cap)
    }

    private func cap(_ key: KeyView) -> CGRect {
        key.visualFrameInSelf.offsetBy(dx: key.frame.minX, dy: key.frame.minY)
    }

    /// Only the last row's keycaps move. Every touch tile, and so every tap
    /// and every swipe, is where it was.
    @Test(arguments: phones, [SpaceBarLift.raised, .high])
    func liftingTheBarMovesOnlyItsKeycaps(phone: Phone, lift: SpaceBarLift) {
        let (view, metrics) = board(phone)
        let tiles = view.subviews.compactMap { $0 as? KeyView }.map(\.frame), before = caps(view)
        view.spaceBarLift = lift
        view.layoutIfNeeded()
        #expect(view.subviews.compactMap { $0 as? KeyView }.map(\.frame) == tiles)
        let bottom = view.bounds.maxY - metrics.bottomInset
        for (cap, old) in zip(caps(view), before) {
            if old.maxY == bottom {
                #expect(cap.minY == old.minY - lift.rise && cap.maxY == old.maxY - lift.gapBelow)
                #expect(cap.minX == old.minX && cap.width == old.width)
            } else {
                #expect(cap == old)
            }
        }
        #expect(before.count { $0.maxY == bottom } >= 4)
    }

    @Test(arguments: SpaceBarLift.allCases)
    func theGapUnderTheBarTypesASpace(lift: SpaceBarLift) {
        let (view, _) = board(Self.phones[3])
        view.spaceBarLift = lift
        view.layoutIfNeeded()
        let cap = cap(key(.space, in: view)), x = key(.input("м"), in: view).frame.midX
        for y in [cap.minY + 4, cap.midY, cap.maxY - 0.5, view.bounds.maxY - 6, view.bounds.maxY - 0.5] {
            #expect(typed(at: CGPoint(x: x, y: y), on: view) == .space, "\(y)")
        }
        // The row above keeps its own fringe: see `rowTouchShift`.
        #expect(typed(at: CGPoint(x: x, y: key(.space, in: view).frame.minY + 3), on: view) == .input("м"))
    }

    /// Nothing is lost under the bar on these, or its row holds digits.
    @Test func theBarStaysPutWhereNoTapsAreLost() {
        #expect(!KeyboardMetrics.forWidth(375, screenLength: 667).losesLowSpaceTaps)
        #expect(!KeyboardMetrics.forWidth(852, screenLength: 852).losesLowSpaceTaps)
        #expect(!KeyboardMetrics.forWidth(375, screenLength: 1210).losesLowSpaceTaps)
        let (view, _) = board(Self.phones[3])
        view.update(layer: .numpad, shift: .lowercase)
        view.layoutIfNeeded()
        let before = caps(view)
        view.spaceBarLift = .high
        view.layoutIfNeeded()
        #expect(caps(view) == before)
    }

    @Test func aSpaceTapReportsItsHeightAboveTheEdge() {
        let (view, _) = board(Self.phones[3])
        var heights: [CGFloat] = []
        view.onSpaceTouch = { heights.append($0) }
        let space = key(.space, in: view)
        _ = typed(at: CGPoint(x: space.frame.midX, y: view.bounds.maxY - 6), on: view)
        _ = typed(at: CGPoint(x: key(.input("м"), in: view).frame.midX, y: space.frame.minY - 20), on: view)
        #expect(heights == [6])
    }
}
#endif
