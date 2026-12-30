# Releasing

There is one way to make a signed build, `tools/release/archive.sh`. The Release
workflow runs it for TestFlight, `tools/install.sh` for a phone on your desk.

A release is a pull request. When it is merged, the
[Release workflow](../.github/workflows/release.yml) does the rest.

## Making a release

1. On a branch, raise `MARKETING_VERSION`: once in `project.yml`, twice in
   `MonKeyboard.xcodeproj/project.pbxproj`. CI fails if they differ.
2. Add `releases/<version>.md`, written for testers, in plain language:

   ```markdown
   ## What's new

   - Latin mode: the first letter of a word is no longer doubled.

   ## What to test

   - Write a few sentences in Latin mode in the apps you use most.
   ```

   The same text goes to GitHub and, as plain text, to TestFlight's "What to
   Test". TestFlight takes up to 4000 characters and no emoji, `✓`, `<` or `>`;
   CI checks this.
3. Run every test on your Mac, with the speech model in place
   ([BUILDING.md](BUILDING.md#tests)). CI does not run them, so nothing else
   stops a broken release.
4. Open the pull request and merge it when CI is green.

The workflow then

- downloads the speech model for voice typing ([VOICE.md](VOICE.md)), then builds
  and signs the app, with the number of commits on `main` as its build number,
  and uploads it to TestFlight;
- writes the test note, adds the build to the public group and submits it for
  Apple's beta review (internal testers get it without a review);
- creates the tag `v<version>` and the GitHub release: the notes, then the list
  of merged pull requests.

A version whose tag exists is never released again.

## Installing on your own iPhone

To try a commit on a phone before it is released:

```sh
tools/voice/fetch.sh   # once per checkout: the speech model
tools/install.sh
```

It builds the commit that is checked out, signs it ad hoc, installs it and shows
the version on the phone before and after. The build number is the number of
commits, so it stops if there are uncommitted changes. The phone has to be
unlocked, on a cable or the same Wi-Fi, and registered with the team.

**Never delete the app first.** iOS deletes the user's words, shortcuts and
swipe recordings with it. Make a backup in Тохиргоо → Нөөцлөлт before you
install, and if iOS refuses the install, find out why instead of deleting.

The settings come from the environment or from `~/.config/monkeyboard/env`,
outside the repository so that every checkout finds it:

```sh
ASC_KEY_ID=      # the same three as the secrets below,
ASC_ISSUER_ID=
ASC_KEY_PATH=    # but with the path of the .p8 file
DEVICE_ID=       # from: xcrun devicectl list devices
```

## When it fails

Fix the cause and re-run the failed jobs from the Actions tab. A build that was
already uploaded is not uploaded twice. If the fix is a pull request of its own,
merging it starts the release again with a new build number.

## Setup

The GitHub environment `testflight` accepts only `main` and holds three secrets:

| Secret | What it is |
|---|---|
| `ASC_KEY_ID` | ID of an App Store Connect API key with the Admin role |
| `ASC_ISSUER_ID` | Issuer ID of that key |
| `ASC_KEY_P8` | The contents of its `.p8` file |

No certificate or profile is stored: Apple holds the distribution certificate,
and the key lets the export use it. For another Apple account, replace the
secrets and change the team and the identifiers ([BUILDING.md](BUILDING.md)).

Keys, device IDs and personal paths never go into the repository. The team ID
and the bundle IDs in `project.yml` are not secret: every copy of the app
carries them.
