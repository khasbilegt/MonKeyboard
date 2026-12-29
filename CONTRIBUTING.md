# Contributing

`main` is protected: every change, the maintainer's included, goes through a
pull request with a green CI.

1. Branch from `main`.
2. Make one change, with a test where one is possible.
   [docs/BUILDING.md](docs/BUILDING.md) covers building and testing.
3. Open a pull request. Its title ends up in the release notes, so say what
   changes for the user: "Latin: the first letter no longer doubles".
4. Merge when CI is green and the branch is up to date with `main`.

CI runs SwiftLint, the package tests on a Mac and in a simulator, the UI tests,
and a Release build for a device. SwiftLint looks for mistakes, not for style;
follow the layout of the code around you.

Releases are pull requests too: [docs/RELEASING.md](docs/RELEASING.md).

Found a bug, or a word that is missing or wrong? Open an
[issue](https://github.com/khasbilegt/MonKeyboard/issues).
