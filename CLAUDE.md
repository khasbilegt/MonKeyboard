# MonKeyboard

Native iOS keyboard for Mongolian Cyrillic: the app (`App/`), the keyboard
extension (`Keyboard/`) and the package both use (`Packages/MonKeyboardKit`).

- **Changes:** `CONTRIBUTING.md`. Each change is its own pull request; never push
  to `main`. Run every test on this Mac before pushing, simulator and UI tests
  included, since CI runs none of them.
- **Building and tests:** `docs/BUILDING.md`. Read its "Worth knowing" section
  before touching the keyboard's views or touch handling.
- **Releases, and installing on a phone:** `docs/RELEASING.md`. Signed builds come
  only from `tools/release/archive.sh`; do not add a second way.
- **Phone installs:** go over the current app, never after deleting it, and only
  once the user has a backup or has agreed to go without one.
- **Looks:** match the system keyboard by measuring screenshots, not by eye
  (`docs/KEY-MEASUREMENTS.md`).
- **Public repository:** no keys, device IDs, personal paths or contact details in
  files, commits or pull requests. Scripts take them from the environment.
