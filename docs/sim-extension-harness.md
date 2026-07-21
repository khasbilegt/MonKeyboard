# Running the real keyboard extension on the simulator

The Lab and unit tests never exercise the real extension container. To test
the actual extension (backdrop, appearance resolution, container chrome) on
the MonKeyboard-Test simulator:

1. **Enable the keyboard via Settings UI automation** — the
   `defaults write com.apple.Preferences AppleKeyboards` trick does NOT
   register a third-party keyboard on iOS 26 (it shows in the Settings list
   but never becomes an input mode). Automate: Settings → General →
   Keyboard → "Keyboards," → Add New Keyboard → MonKeyboard.
2. **Delete every other keyboard** (swipe-left each cell → Delete; the
   nav-bar Edit button does not respond to XCUITest taps). With MonKeyboard
   as the only keyboard it comes up by default in any text field — this
   sidesteps globe cycling entirely.
   Globe cycling is a trap: the first switch into a third-party keyboard
   presents the system "Quickly Change Keyboards" education sheet, whose
   Continue button lives in the text-input UI process and is invisible to
   XCUITest queries (coordinate-tap ~(0.5, 0.948) of the screen dismisses
   it).
3. **Host field**: the app's Миний үгс "Шинэ үг" text field.
4. Element queries cannot see the extension's views from the host app's
   process — assert via screenshots (`XCTAttachment`), not `exists`.
   Export with `xcrun xcresulttool export attachments`.
5. Extension logs: `NSLog` in the extension, read with
   `xcrun simctl spawn <udid> log show --last 10m --predicate
   'eventMessage CONTAINS "<tag>"'`.

Simulator rendering caveats (device-only ground truth):

- The sim renders the keyboard material as flat (23,23,23) dark and does
  NOT draw the ~17pt container lip above the extension's view that devices
  show — never color-match from sim screenshots; measure the owner's
  device screenshots instead.
- Confirmed by probe: subviews placed above the extension view's top edge
  are clipped — the lip region cannot be painted by the extension.
