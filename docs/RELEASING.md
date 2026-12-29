# Releasing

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
3. Open the pull request and merge it when CI is green. On a release, CI also
   runs every simulator and UI test, so it takes about half an hour.

The workflow then

- builds and signs the app, with the number of commits on `main` as its build
  number, and uploads it to TestFlight;
- writes the test note, adds the build to the public group and submits it for
  Apple's beta review (internal testers get it without a review);
- creates the tag `v<version>` and the GitHub release: the notes, then the list
  of merged pull requests.

A version whose tag exists is never released again.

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
