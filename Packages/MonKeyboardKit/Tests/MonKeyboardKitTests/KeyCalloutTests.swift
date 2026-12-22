#if canImport(UIKit)
import Testing
import UIKit
@testable import MonKeyboardKit

/// The bubble over a pressed key and the strip over a held one. UIKit, so
/// this suite runs in the iOS simulator only.
@MainActor
@Suite struct KeyCalloutTests {

    private let font = UIFont.systemFont(ofSize: 24.5)

    @Test func tileStandsCentredOverItsKey() {
        let callout = KeyCalloutView()
        let key = CGRect(x: 160, y: 120, width: 26, height: 43)
        callout.showTile("х", font: font, key: key, width: 393, rise: 120, dark: true)
        #expect(abs(callout.frame.midX - key.midX) < 0.1)
        #expect(abs(callout.frame.maxY - (key.minY - KeyCalloutView.gap)) < 0.1)
        #expect(callout.frame.width > key.width && callout.frame.height > key.height)
    }

    @Test(arguments: [CGFloat(6.5), 360.5])
    func calloutsStayOnScreenAtTheEdges(x: CGFloat) {
        let callout = KeyCalloutView()
        let key = CGRect(x: x, y: 120, width: 26, height: 43)
        callout.showTile("ю", font: font, key: key, width: 393, rise: 120, dark: false)
        #expect(callout.frame.minX >= 0 && callout.frame.maxX <= 393)
        callout.showOptions(["1", "2", "3", "4", "5", "6"], selected: 0, font: font, key: key,
                            width: 393, rise: 120, dark: false)
        #expect(callout.frame.minX >= 0 && callout.frame.maxX <= 393)
    }

    /// Nothing can be drawn above the keyboard's own window.
    @Test func topRowCalloutsFitTheRoomTheyHave() {
        let callout = KeyCalloutView()
        let key = CGRect(x: 160, y: 40, width: 26, height: 43)
        callout.showTile("ш", font: font, key: key, width: 393, rise: 38, dark: true)
        #expect(callout.frame.minY >= key.minY - 38)
        callout.showOptions(["ш", "щ"], selected: 0, font: font, key: key, width: 393, rise: 38, dark: true)
        #expect(callout.frame.minY >= key.minY - 38)
    }

    /// A strip moved in from the screen's edge must not leave the lit option
    /// away from the finger.
    @Test(arguments: [Layer.letters, .numbers, .symbols], [CGFloat(375), 393, 402, 430])
    func litOptionStaysOverTheHeldKey(layer: Layer, width: CGFloat) {
        let keyboard = KeyboardView(frame: CGRect(x: 0, y: 0, width: width, height: 300))
        keyboard.update(layer: layer, shift: .lowercase)
        keyboard.layoutIfNeeded()
        let held = keyboard.subviews.compactMap { $0 as? KeyView }.filter { !$0.key.alternates.isEmpty }
        #expect(!held.isEmpty)
        for key in held {
            key.showAlternates(selected: key.key.ownAlternateIndex)
            let callout = key.subviews.compactMap { $0 as? KeyCalloutView }.first!
            let lit = callout.convert(callout.selectedFrame, to: key)
            #expect(lit.minX...lit.maxX ~= key.visualFrameInSelf.midX, "\(key.key.action) @\(width)")
        }
    }

    @Test func everyHeldKeyStartsOnItsOwnCharacter() {
        for (text, options) in MongolianLayout.alternates {
            let key = Key(.input(text), alternates: options)
            #expect(options[key.ownAlternateIndex] == text)
        }
    }
}
#endif
