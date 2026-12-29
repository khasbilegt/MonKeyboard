#!/bin/bash
# Builds the commit that is checked out and installs it on an iPhone, over the
# app that is there. Signing is the same as for TestFlight (tools/release/).
#
#   tools/install.sh
#
# Settings come from the environment or from ~/.config/monkeyboard/env, which
# docs/RELEASING.md describes.
set -euo pipefail
cd "$(dirname "$0")/.."

settings=${MONKEYBOARD_ENV:-$HOME/.config/monkeyboard/env}
if [ -f "$settings" ]; then
  set -a
  # shellcheck source=/dev/null
  . "$settings"
  set +a
fi
for name in ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_PATH DEVICE_ID; do
  [ -n "${!name:-}" ] || { echo "$name is not set (docs/RELEASING.md)" >&2; exit 1; }
done

# The build number is the number of commits, so it has to stand for a commit.
[ -z "$(git status --porcelain)" ] || { echo "commit your changes first" >&2; exit 1; }
build=$(git rev-list --count HEAD)
bundle=$(sed -nE 's/^ *PRODUCT_BUNDLE_IDENTIFIER: *([^ ]+).*/\1/p' project.yml | head -1)

on_phone() {
  xcrun devicectl device info apps --device "$DEVICE_ID" --bundle-id "$bundle"
}
echo "On the phone now:"
on_phone # also stops here if the phone cannot be reached

out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
echo "Building $build, a few minutes..."
if ! tools/release/archive.sh "$build" "$out" release-testing > "$out/log" 2>&1; then
  tail -40 "$out/log" >&2
  exit 1
fi
ditto -x -k "$out/MonKeyboard.ipa" "$out/ipa"
xcrun devicectl device install app --device "$DEVICE_ID" "$out/ipa/Payload/MonKeyboard.app"
echo "On the phone after installing $build:"
on_phone
