# Contributing

`main` is protected: every change, the maintainer's included, goes through a
pull request with a green CI.

1. Branch from `main`.
2. Make one change, with a test where one is possible.
3. Run all the tests before you push, the simulator and UI tests included
   ([docs/BUILDING.md](docs/BUILDING.md)), and say in the pull request what you
   ran. CI does not run those until a release.
4. Open a pull request. Its title ends up in the release notes, so say what
   changes for the user: "Latin: the first letter no longer doubles".
5. Merge when CI is green and the branch is up to date with `main`.

CI runs SwiftLint, the package tests on a Mac and a Release build for a device;
a release's pull request also gets the simulator and UI tests. SwiftLint looks
for mistakes, not for style; follow the layout of the code around you.

Releases are pull requests too: [docs/RELEASING.md](docs/RELEASING.md).

Found a bug, or a word that is missing or wrong? Open an
[issue](https://github.com/khasbilegt/MonKeyboard/issues).
