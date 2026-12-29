#if canImport(UIKit)
import Testing
import UIKit
@testable import MonKeyboardKit

/// Where the keys stand on each phone, against the system Mongolian keyboard
/// measured in the iOS 27.2 simulator. UIKit, so simulator only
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

    private func board(
        _ phone: Phone, layer: Layer = .letters, padSymbols: [String] = []
    ) -> (KeyboardView, KeyboardMetrics) {
        let metrics = KeyboardMetrics.forWidth(phone.width, screenLength: phone.height, nativeScale: phone.nativeScale)
        let view = KeyboardView(frame: CGRect(x: 0, y: 0, width: phone.width, height: metrics.keyboardHeight))
        view.fixedMetrics = metrics
        view.numpadSymbols = padSymbols
        view.update(layer: layer, shift: .lowercase)
        view.layoutIfNeeded()
        return (view, metrics)
    }

    private func key(_ action: Key.Action, in view: KeyboardView) -> KeyView {
        view.subviews.compactMap { $0 as? KeyView }.first { $0.key.action == action }!
    }

    /// The keycap as drawn; the touch tile around it reaches into the gaps.
    private func cap(_ key: KeyView) -> CGRect { key.frame.inset(by: key.visualInsets) }

    /// Our keycaps are drawn where the system's are, to within a point.
    @Test(arguments: phones)
    func rowsStandWhereTheSystemsDo(phone: Phone) {
        let (view, metrics) = board(phone)
        // iOS ends the window 75 pt above the bottom of the screen.
        let top = phone.height - 75 - metrics.keyboardHeight
        #expect(metrics.rowHeight == phone.key)
        for (action, system) in zip([Key.Action.input("ү"), .input("й"), .input("я"), .space], phone.rows) {
            let drawn = top + cap(key(action, in: view)).minY
            #expect(abs(drawn - system) <= 1, "\(phone.name): row at \(drawn), system's at \(system)")
        }
    }

    /// The space bar ends where the system's does, or at the window's edge
    /// where the system's goes on below it. Its tile takes every touch down to
    /// the edge either way.
    @Test(arguments: phones)
    func theSpaceBarEndsWithTheSystemsOrAtTheEdge(phone: Phone) {
        let (view, metrics) = board(phone)
        let edge = phone.height - 75, top = edge - metrics.keyboardHeight
        let space = key(.space, in: view)
        let systemEnd = phone.rows[3] + phone.key
        #expect(abs(top + cap(space).maxY - min(systemEnd, edge)) <= 1,
                "\(phone.name): space bar ends at \(top + cap(space).maxY), system's at \(systemEnd)")
        #expect(cap(space).maxY <= view.bounds.maxY + 0.01)
        #expect(abs(cap(space).height - (phone.key - metrics.lastRowCut)) < 0.01)
        #expect(abs(space.frame.maxY - view.bounds.maxY) < 0.01)
        // Only the last row gives way.
        #expect(abs(cap(key(.input("я"), in: view)).height - phone.key) < 0.01)
    }

    /// The digits, the signs and both number pads (with and without the strip
    /// of symbols) end inside the window too, and no key is squeezed flat.
    @Test(arguments: zip([Layer.numbers, .symbols, .numpad, .numpad], [[], [], [], ["."]]))
    func noLayerIsDrawnPastTheEdge(layer: Layer, padSymbols: [String]) {
        let (view, _) = board(Self.phones[3], layer: layer, padSymbols: padSymbols)
        let caps = view.subviews.compactMap { $0 as? KeyView }.map { cap($0) }
        #expect(!caps.isEmpty)
        #expect(caps.allSatisfy { $0.maxY <= view.bounds.maxY + 0.01 && $0.height > 25 })
    }

    @Test func homeButtonPhonesAndLandscapeKeepTheirSizes() {
        let se = KeyboardMetrics.forWidth(375, screenLength: 667)
        #expect(se.rowHeight == 43 && se.lastRowCut == 0 && se.keyboardHeight == 243)
        let landscape = KeyboardMetrics.forWidth(852, screenLength: 852)
        #expect(landscape.lastRowCut == 0)
        // A phone-wide window on an iPad is not a phone.
        #expect(KeyboardMetrics.forWidth(375, screenLength: 1210).lastRowCut == 0)
    }

    /// 317 pt as on iOS, whatever the last row of letters gives up.
    @Test func theEmojiPanelKeepsItsHeight() {
        let pro = KeyboardMetrics.forWidth(393, screenLength: 852)
        #expect(pro.keyboardHeight == 239 && pro.emojiPanelHeight == 317)
        let proMax = KeyboardMetrics.forWidth(440, screenLength: 956)
        #expect(proMax.keyboardHeight == 258 && proMax.emojiPanelHeight == 332)
    }

    /// Emoji search puts the keys under the panel's field and results, on the
    /// same bottom edge: they stand where the letters' do.
    @Test(arguments: phones)
    func searchKeepsTheKeysInPlace(phone: Phone) {
        let (letters, metrics) = board(phone)
        let height = metrics.emojiPanelHeight - EmojiPanelView.searchKeysTop
        let search = KeyboardView(frame: CGRect(x: 0, y: 0, width: phone.width, height: height))
        search.fixedMetrics = metrics
        search.hidesSuggestionBar = true
        search.update(layer: .letters, shift: .lowercase)
        search.layoutIfNeeded()
        for action in [Key.Action.input("ү"), .input("я"), .space] {
            let typing = cap(key(action, in: letters)), searching = cap(key(action, in: search))
            #expect(abs((letters.bounds.maxY - typing.minY) - (search.bounds.maxY - searching.minY)) < 0.01)
            #expect(abs(typing.height - searching.height) < 0.01)
        }
    }

    // MARK: Touches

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

    /// Keys are touched where they are drawn: a row ends halfway to the next.
    @Test func rowsChangeHandsHalfwayBetweenTheKeys() {
        let (view, _) = board(Self.phones[3])
        let letter = key(.input("м"), in: view), space = key(.space, in: view)
        let boundary = (cap(letter).maxY + cap(space).minY) / 2, x = letter.frame.midX
        #expect(typed(at: CGPoint(x: x, y: boundary - 1), on: view) == .input("м"))
        #expect(typed(at: CGPoint(x: x, y: boundary + 1), on: view) == .space)
        #expect(typed(at: CGPoint(x: x, y: view.bounds.maxY - 0.5), on: view) == .space)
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
