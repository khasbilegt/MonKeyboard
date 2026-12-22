#if canImport(UIKit)
import Testing
import UIKit
@testable import MonKeyboardKit

/// Two thumbs overlap on every fast word. UIKit, so simulator only (see
/// EmojiSearchLayoutTests).
@MainActor
@Suite struct KeyRolloverTests {

    private final class Finger: UITouch {
        var point = CGPoint.zero
        override func location(in view: UIView?) -> CGPoint { point }
    }

    @MainActor private final class Board {
        let view = KeyboardView()
        var typed: [Key.Action] = []

        init(layer: Layer = .letters) {
            view.frame = CGRect(x: 0, y: 0, width: 402, height: 270)
            view.swipeTypingEnabled = true
            view.update(layer: layer, shift: .lowercase)
            view.layoutIfNeeded()
            view.onKey = { [unowned self] key in
                typed.append(key.action)
                if case .switchLayer(let target) = key.action {
                    view.update(layer: target, shift: .lowercase)
                    view.layoutIfNeeded()
                }
            }
        }

        func press(_ action: Key.Action) -> Finger {
            let key = view.subviews.compactMap { $0 as? KeyView }.first { $0.key.action == action }!
            let finger = Finger()
            finger.point = CGPoint(x: key.frame.midX, y: key.frame.midY)
            view.touchesBegan([finger], with: nil)
            return finger
        }

        func lift(_ finger: Finger) { view.touchesEnded([finger], with: nil) }

        func slide(_ finger: Finger, by dx: CGFloat) {
            for _ in 0..<10 {
                finger.point.x += dx / 10
                view.touchesMoved([finger], with: nil)
            }
        }
    }

    @Test func overlappingKeysTypeInTheOrderTheyWerePressed() {
        let board = Board()
        let a = board.press(.input("н"))
        let b = board.press(.space)
        #expect(board.typed == [.input("н")], "the next press settles the one before")
        board.lift(b)
        board.lift(a)
        #expect(board.typed == [.input("н"), .space], "and it types once")
    }

    @Test func backspaceDeletesTheLetterStillHeld() {
        let board = Board()
        let a = board.press(.input("н"))
        let b = board.press(.backspace)
        board.lift(a)
        board.lift(b)
        #expect(board.typed == [.input("н"), .backspace])
    }

    @Test func switchingLayersKeepsTheLetterStillHeld() {
        let board = Board()
        let a = board.press(.input("н"))
        let b = board.press(.switchLayer(.numbers))
        board.lift(a)
        board.lift(b)
        #expect(board.typed == [.input("н"), .switchLayer(.numbers)])
    }

    /// Holding 123 and tapping a digit: the switcher is not a key to settle.
    @Test func aHeldSwitcherIsLeftAlone() {
        let board = Board()
        let a = board.press(.switchLayer(.numbers))
        let b = board.press(.input("5"))
        board.lift(b)
        board.lift(a)
        #expect(board.typed == [.switchLayer(.numbers), .input("5")])
    }

    /// A stray second touch must not cut a word gesture short.
    @Test func aSwipeUnderWayIsLeftAlone() {
        let board = Board()
        var strokes = 0
        board.view.onGesture = { _ in strokes += 1; return true }
        let a = board.press(.input("н"))
        board.slide(a, by: 120)
        let b = board.press(.space)
        board.lift(a)
        #expect(strokes == 1)
        board.lift(b)
        #expect(board.typed == [.space])
    }

    /// Nor one that has set off but not travelled far enough to arm yet.
    @Test func aSwipeSettingOffIsLeftAlone() {
        let board = Board()
        var strokes = 0
        board.view.onGesture = { _ in strokes += 1; return true }
        let a = board.press(.input("н"))
        board.slide(a, by: 18)
        let b = board.press(.space)
        board.lift(b)
        board.slide(a, by: 120)
        board.lift(a)
        #expect(strokes == 1)
        #expect(board.typed == [.space])
    }

    /// A thumb that merely rolls on its key is still typing.
    @Test func aRollingThumbStillSettles() {
        let board = Board()
        let a = board.press(.input("н"))
        board.slide(a, by: 5)
        let b = board.press(.space)
        board.lift(b)
        board.lift(a)
        #expect(board.typed == [.input("н"), .space])
    }
}
#endif
