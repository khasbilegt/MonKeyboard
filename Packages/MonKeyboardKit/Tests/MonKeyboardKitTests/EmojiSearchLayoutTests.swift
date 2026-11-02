#if canImport(UIKit)
import Testing
import UIKit
@testable import MonKeyboardKit

/// Emoji search's arrangement of keys and panel. UIKit, so this suite runs
/// in the iOS simulator only:
///   xcodebuild test -scheme MonKeyboardKit \
///     -destination 'platform=iOS Simulator,name=iPhone 17 Pro' (in the package dir)
@MainActor
@Suite struct EmojiSearchLayoutTests {

    /// Keys and panel as the extension stacks them, in search mode.
    private func searchStack() -> (container: UIView, keyboard: KeyboardView, panel: EmojiPanelView) {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 402, height: 317))
        let keyboard = KeyboardView()
        let panel = EmojiPanelView()
        container.addSubview(keyboard)
        container.addSubview(panel)
        panel.frame = container.bounds
        let top = EmojiPanelView.searchKeysTop
        keyboard.frame = CGRect(x: 0, y: top, width: 402, height: 317 - top)
        keyboard.showsEmojiKey = true
        panel.beginSearch()
        EmojiPanelView.arrange(keyboard: keyboard, under: panel, searching: true)
        keyboard.update(layer: .letters, shift: .lowercase)
        container.layoutIfNeeded()
        keyboard.layoutIfNeeded()
        panel.layoutIfNeeded()
        return (container, keyboard, panel)
    }

    private func key(_ text: String, in keyboard: KeyboardView) -> KeyView {
        keyboard.subviews.compactMap { $0 as? KeyView }.first { $0.key.action == .input(text) }!
    }

    /// The pressed key's balloon, in the container's coordinates.
    private func calloutFrame(of key: KeyView, in container: UIView) -> CGRect {
        key.setPressed(true)
        defer { key.setPressed(false) }
        let callout = key.subviews.first { String(describing: type(of: $0)) == "CalloutView" && !$0.isHidden }!
        return callout.convert(callout.bounds, to: container)
    }

    /// Regression, build 146→148: the top row's balloons were squashed for
    /// lack of room and drawn under the panel's results row.
    @Test func topRowCalloutRisesOverTheResultsRowAtFullSize() {
        let (container, keyboard, _) = searchStack()
        let top = calloutFrame(of: key("ц", in: keyboard), in: container)
        let lower = calloutFrame(of: key("ы", in: keyboard), in: container)
        #expect(top.minY < keyboard.frame.minY, "top-row callout does not rise above the keys")
        #expect(top.minY >= 0, "callout leaves the keyboard window")
        #expect(abs(top.height - lower.height) < 1, "top-row callout squashed: \(top.height) vs \(lower.height)")
    }

    @Test func keysDrawInFrontOfThePanelButThePanelKeepsItsControls() {
        let (container, keyboard, panel) = searchStack()
        #expect(container.subviews.last === keyboard)
        // The search field and results row are the panel's to touch.
        let field = container.hitTest(CGPoint(x: 200, y: 30), with: nil)
        #expect(field?.isDescendant(of: panel) == true)
        let letter = container.hitTest(CGPoint(x: 200, y: 160), with: nil)
        #expect(letter?.isDescendant(of: keyboard) == true)
    }

    /// Owner, build 153: results were drawn bigger than the grid's emoji.
    @Test func resultsDrawAtTheGridsSize() {
        let (_, _, panel) = searchStack()
        panel.showSearch(query: "гал", results: ["🔥", "🚒"])
        panel.layoutIfNeeded()
        let strip = panel.subviews.compactMap { $0 as? ResultsStrip }.first!
        let result = strip.subviews.compactMap { $0 as? UIButton }.first!
        let gridFont = EmojiCell.font(forPitch: result.frame.width)
        #expect(result.titleLabel?.font.pointSize == gridFont.pointSize)
        #expect(abs(result.frame.width - 54.2) < 0.5, "results not spaced like the grid")
    }

    @Test func backButtonShowsOnlyInSearchAndLeaves() {
        let (container, keyboard, panel) = searchStack()
        let back = panel.subviews.compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "keyboard" }!
        #expect(!back.isHidden)
        // A circle at the field's right end, like the system's Genmoji button.
        #expect(back.frame.width == back.frame.height)
        #expect(abs(back.frame.maxX - (panel.bounds.width - 9.3)) < 0.5)
        var left = false
        panel.onBack = { left = true }
        // Package tests run without a UIApplication, which sendActions needs:
        // call what the button has registered for a tap instead.
        for target in back.allTargets {
            for name in back.actions(forTarget: target, forControlEvent: .touchUpInside) ?? [] {
                _ = (target as NSObject).perform(NSSelectorFromString(name), with: back)
            }
        }
        #expect(left)

        panel.endSearch()
        EmojiPanelView.arrange(keyboard: keyboard, under: panel, searching: false)
        #expect(back.isHidden)
        #expect(keyboard.calloutHeadroom == 0)
        #expect(container.subviews.last === panel)
    }
}
#endif
