# Build & release runbook

How MonKeyboard builds are versioned, produced, installed on the owner's
iPhone, and reported. Follow this exactly in any session.

## Versioning

- **Marketing version**: `MARKETING_VERSION` in `project.yml` (currently 0.1.2).
- **Build number = `git rev-list --count HEAD`**, stamped automatically by
  `tools/device-build.sh` at build time. Every commit bumps it — so **always
  commit before building**, and never build device installs from a dirty tree.
- The app shows `vX.Y.Z (N)` in the home-screen footer and in Тухай (About).
  The owner uses the footer to verify they're on the latest build.

## Device build + install (headless)

Signing lives in the GUI login session's keychain; this shell can't reach it,
so builds run through a LaunchAgent. Install needs no signing. The Release
device build signs under the Oneline team straight from the GUI keychain — the
App Store Connect API key (see TestFlight section) is **only** for
distribution, not device installs (proven build 57: signed fine with no
`~/.appstoreconnect/` present).

The LaunchAgent plist lives outside the repo (`~/Library/LaunchAgents/`) and has
gone missing more than once. A canonical copy is checked in at
`tools/com.oneline.monkeyboard.devicebuild.plist`; restore it if absent.

```sh
cd ~/Developer/MonKeyboard

# 0. Full test suite first (unit + UI on a booted iPhone sim — see
#    "Environment facts" for the current sim id): swift test in
#    Packages/MonKeyboardKit, then xcodebuild test with CODE_SIGNING_ALLOWED=NO.
# 1. Commit (this determines the build number).

# 2. Build in the GUI session:
cp tools/com.oneline.monkeyboard.devicebuild.plist ~/Library/LaunchAgents/  # if missing
cp tools/device-build.sh /tmp/mkb-build.sh
launchctl bootout gui/$(id -u)/com.oneline.monkeyboard.devicebuild 2>/dev/null
rm -f /tmp/mkb-device-build.log
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.oneline.monkeyboard.devicebuild.plist
launchctl kickstart gui/$(id -u)/com.oneline.monkeyboard.devicebuild
# RunAtLoad races launchd — kickstart is mandatory. Verify
# /tmp/mkb-device-build.log exists within seconds or the job never started.

# 3. Wait for "exit: 0" in /tmp/mkb-device-build.log (Monitor tool, ~2-4 min).

# 4. Install (iPhone must be on cable or same Wi-Fi, unlocked):
launchctl bootout gui/$(id -u)/com.oneline.monkeyboard.devicebuild
APP=$(find ~/Library/Developer/Xcode/DerivedData/MonKeyboard-*/Build/Products/Release-iphoneos -maxdepth 1 -name MonKeyboard.app | head -1)
plutil -p "$APP/Info.plist" | grep CFBundleVersion   # MUST match git rev-list --count HEAD
xcrun devicectl device install app --device 928364D0-CD8C-53E9-817D-75007C10C0C3 "$APP"
```

### The user's data: before every install

**Uninstalling the app deletes everything the user made** (words, removed
words, shortcuts, learned words, swipe recordings): iOS removes the App Group
container with the last app that uses it. It happened to the owner on
2026-12-23, moving from TestFlight 200 to a directly installed 203.

- Tell the owner every time: install **over** the current app, never delete it
  first. If iOS refuses, stop and work out why.
- Have a copy first: Тохиргоо → Нөөцлөлт, a backup from today in iCloud or in
  a file. `devicectl` is no substitute: it reaches only `Library`, `Documents`
  and `tmp`, so it copies the recordings and settings but not `monkeyboard.db`,
  which holds the words and shortcuts ("Access restricted", 2026-12-23).
  Without a copy, get the owner's OK before installing.

### iCloud capability (one-time, by hand)

Not done yet, so the entitlement is out of the app (d169508 has it; restore
`App/MonKeyboard.entitlements` from there afterwards). It asks for the container
`iCloud.com.oneline.mongolian` (iCloud Documents). Signing headlessly stopped
with "Authentication failed" and "doesn't include the iCloud capability"
(2026-12-23), though the same API key reads App Store Connect fine; most likely
a key may not create containers. Until an account holder does this at
<https://developer.apple.com/account/resources>, **no build with the
entitlement signs**; without it the app says iCloud is unavailable and file
backups still work. Not yet proven: that signing works
afterwards, and that a directly installed and a TestFlight build see the same
container.

1. Identifiers → + → iCloud Containers → `iCloud.com.oneline.mongolian`.
   (A container cannot be deleted later.)
2. Identifiers → App IDs → `com.oneline.mongolian` → iCloud → "Include CloudKit
   support" → Edit → tick the container → Save.

## TestFlight archive + upload

**Proven working 2026-07-23** — build 0.1.0 (41) accepted by App Store
Connect (app "Oneline Keyboard", `com.oneline.mongolian`, id 6793871466).

Same LaunchAgent pattern as device builds, but with `tools/archive-build.sh`
(signs with Oneline team `C8F3N5TS8C`, exports an app-store IPA to
`/tmp/mkb-archive/export/MonKeyboard.ipa`):

```sh
cp tools/archive-build.sh /tmp/mkb-build.sh
# then the same bootout/bootstrap/kickstart dance as above
```

**No Apple ID is signed into Xcode on this Mac** (verified 2026-07-22:
empty account list; dev-team device builds only work because those certs
already sit in the GUI keychain). Distribution signing and upload therefore
require an App Store Connect API key:

- `.p8` at `~/.appstoreconnect/private_keys/AuthKey_<KEYID>.p8`
- `~/.appstoreconnect/config` containing `KEY_ID=…` and `ISSUER_ID=…`
  (archive-build.sh sources it and passes `-authenticationKey*` flags)
- Key role must be **Admin** — that's what's needed to mint the
  Apple Distribution certificate on first run.

Upload after a successful export (needs full Xcode, not CommandLineTools,
or altool isn't found):

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
source ~/.appstoreconnect/config
xcrun altool --upload-app --type ios -f /tmp/mkb-archive/export/MonKeyboard.ipa \
  --apiKey $KEY_ID --apiIssuer $ISSUER_ID
```

**Then always set the tester notes** ("What to Test"). altool uploads the
binary only; `tools/testflight-notes.mjs` writes the notes through the ASC API
with the same key. Find the previous TestFlight build with `--list`, and write
the notes from the commits in between. Each build number is a commit count,
so the commits since build P are `git log --oneline $(git rev-list --reverse HEAD | sed -n Pp)..HEAD`.
Keep them in plain language for testers: what's new, then what to test. The
script waits for the build to show up in App Store Connect (a few minutes
after upload), so run it right after altool.

```sh
node tools/testflight-notes.mjs --list        # e.g. previous build = 95
node tools/testflight-notes.mjs 96 - <<'EOF'
New since build 95:
• …
What to test:
• …
EOF
```

### Version trains (hit 2026-10-14, build 0.1.0 (127))

Build numbers only have to rise **within a marketing version**, and two
trains exist: `0.1.0` (main) and `0.1.1` (the swipe-decoder-experiment
branch, numbered by *its* commit count — up to 132). `--list` shows `?` for
the train, so it can look as if main's next build is already taken. Check
the highest build per train before uploading; main's `0.1.0` was at 115 when
127 went up, and bumping main to `0.1.1` would have collided with 132.
Pass `--version 0.1.0` to `testflight-notes.mjs`, since trains share numbers.

Other 2026-10-14 findings:
- Archive + export now sign without the API key (Oneline's
  cloud-managed distribution cert exists); only `altool` and the notes
  script need `~/.appstoreconnect/`. That folder was found wiped once.
- `whatsNew` rejects some symbols (409 `INVALID_TEXT` on `✓`); keep notes
  to plain text and bullets.
- The notes PATCH can only be retried safely with the real notes — the
  script overwrites, there is no dry run.

### First-run gotchas (all hit and resolved 2026-07-23)

- **App record**: bundle ID `com.oneline.mongolian`, ASC app "Oneline
  Keyboard" (id 6793871466). Must exist before upload — created in the ASC
  UI (the API forbids `apps` CREATE: 403). New App form rejected the
  freshly-registered bundle ID until the concurrent archive's automatic
  signing finished settling it; uncheck macOS (iOS-only app).
- **Keychain hang**: the first archive froze ~20 min at the extension
  CodeSign step — codesign was blocked on a login-keychain auth dialog in
  the GUI session. The owner clicked **Always Allow** to unblock; it won't
  re-prompt. If a future archive stalls with no log progress, that dialog is
  the first thing to check on the Mac screen.
- **iPad orientations (error 90474)**: an iPad-capable app must declare all
  four orientations. Fixed via `INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad`
  (all four) with `_iPhone` kept at three.

## Reporting protocol (owner requirement)

After every successful install, tell the owner in chat:

1. **"v0.1.0 (N) is installed on your iPhone"** — with N verified from the
   built Info.plist, never assumed.
2. **A changelog** of everything since the previous installed build, grouped
   by user-visible impact.
3. What specifically to verify on device this round.

The owner confirms via the footer. If a PushNotification can be sent, send
one when a build lands while they may be away.

## Batching convention

The owner often sends issues one at a time saying more are coming: implement
and commit each, but **hold the device build until they say "ship"** (or the
issue is an active typing blocker). One build per batch.

## Environment facts

- Owner iPhone 15 Pro: devicectl `928364D0-CD8C-53E9-817D-75007C10C0C3`,
  xcodebuild destination `id=00008130-000E082A343A001C`, iOS 26.5.x.
- Simulator for tests: the dedicated `MonKeyboard-Test` device
  (`3C9F46F9-ACF6-4020-B9A1-0814F1384838`) was wiped by an Xcode/CoreSimulator
  update — use any booted iPhone sim instead. Since Xcode 27 that is the
  iOS 27.0 `iPhone 17` = `1031DF64-AC2D-41B0-97CA-7DB040A71687` (full UI
  suite green there 2026-10-14). If xcodebuild reports CoreSimulator
  "out of date," run any `simctl` command once (it swaps in the current
  service), then retry.
- Dev signing: personal team `CGTZ9XF7KN`. For TestFlight/App Store switch
  `DEVELOPMENT_TEAM` to Oneline Technology LLC `C8F3N5TS8C` (already on the
  owner's Apple ID); owner still needs to create the App Store Connect app
  record + API key.
- Simulator builds are unsigned (`CODE_SIGNING_ALLOWED=NO`).
- NEVER give bundle IDs a language-code-like prefix (`mn.*`) — iOS silently
  hides such keyboard extensions (see PLAN.md, regression-tested).
- Simulator/Lab does NOT reproduce device touch-gating issues (gap presses,
  edge delays) — those verify only on the owner's device.
- **Transparent-pixel trap**: the host process does not forward touches that
  land on fully transparent pixels of the remote keyboard layer. The
  extension paints KeyboardView with a 1%-alpha background — never remove
  it. (Diagnosed with the Оношилгоо touch overlay; gap taps produced no
  hitTest in the extension at all.)
- Hit testing is containment-first over contiguous tiles; nearest-key is
  only an out-of-bounds fallback (nearest-center misroutes wide-key edges).
