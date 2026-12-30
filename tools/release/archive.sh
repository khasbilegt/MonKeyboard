#!/bin/bash
# Archives the app and exports a signed IPA. The one way to make a signed build:
# the Release workflow uses it for TestFlight, tools/install.sh for a phone.
#
#   tools/release/archive.sh <build-number> <output-folder> [method]
#
# The method is app-store-connect (the default) or release-testing, an ad hoc
# build for the iPhones registered with the team.
#
# Needs ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (the .p8 file, Admin role).
# No certificate has to be installed: the archive gets an ad hoc signature, only
# to carry the entitlements, and the export signs it again with the certificate
# Apple holds for the team.
set -euo pipefail
cd "$(dirname "$0")/../.."

build=$1
method=${3:-app-store-connect}
mkdir -p "$2"
out=$(cd "$2" && pwd)
# The app builds without the speech model, only with no microphone key and
# nothing to say so. A signed build must have it, and the licences with it.
for file in mn.tzf silero_vad.onnx tinyasr.wasm tinyasr-relaxed.wasm \
  tinyasr-LICENSE.txt silero-vad-LICENSE.txt; do
  [ -s "Packages/MonKeyboardKit/SharedData/Voice/$file" ] ||
    { echo "no $file for voice typing: run tools/voice/fetch.sh" >&2; exit 1; }
done

team=$(sed -nE 's/^ *DEVELOPMENT_TEAM: *"?([A-Z0-9]+)"?.*/\1/p' project.yml)

xcodebuild archive -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$out/MonKeyboard.xcarchive" \
  CURRENT_PROJECT_VERSION="$build" CODE_SIGNING_ALLOWED=NO

app="$out/MonKeyboard.xcarchive/Products/Applications/MonKeyboard.app"
codesign --force --sign - --generate-entitlement-der \
  --entitlements Keyboard/MonKeyboardKeyboard.entitlements \
  "$app/PlugIns/MonKeyboardKeyboard.appex"
codesign --force --sign - --generate-entitlement-der \
  --entitlements App/MonKeyboard.entitlements "$app"

cat > "$out/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>$method</string>
    <key>destination</key>
    <string>export</string>
    <key>teamID</key>
    <string>$team</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
    <key>uploadSymbols</key>
    <true/>
</dict>
</plist>
EOF

xcodebuild -exportArchive -archivePath "$out/MonKeyboard.xcarchive" \
  -exportPath "$out" -exportOptionsPlist "$out/ExportOptions.plist" \
  -allowProvisioningUpdates -authenticationKeyPath "$ASC_KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
