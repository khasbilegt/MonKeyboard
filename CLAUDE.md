# MonKeyboard — session guide

Native iOS Mongolian Cyrillic keyboard (app + extension + MonKeyboardKit
package). Overview: `README.md`. **Build/install/report runbook: `docs/RELEASING.md`
— follow it for every device build, including the owner-reporting protocol
(announce "v0.1.0 (N) installed" + changelog after each install).**

- Build number = git commit count, auto-stamped; app footer shows it.
- Tests: `cd Packages/MonKeyboardKit && swift test` (needs DEVELOPER_DIR to
  full Xcode), full UI suite via xcodebuild on the MonKeyboard-Test simulator.
  UIKit unit tests (`#if canImport(UIKit)`, e.g. EmojiSearchLayoutTests) only
  run in the simulator: in the package dir, `xcodebuild test -scheme
  MonKeyboardKit-Package -destination 'id=<booted sim>'`.
- Parity work is measurement-driven: pixel-sample the owner's screenshots
  (see git history for the /tmp swift sampler scripts) — don't eyeball.
- Owner reviews from their phone; keep Mac-touch requirements at zero.
