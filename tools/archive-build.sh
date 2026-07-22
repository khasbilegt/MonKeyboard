#!/bin/zsh
# TestFlight archive + IPA export. Runs in the GUI session via the
# com.oneline.monkeyboard.devicebuild LaunchAgent (cp to /tmp/mkb-build.sh),
# same as device-build.sh — distribution signing needs the login keychain.
# Signs with the Oneline Technology LLC team (C8F3N5TS8C), overriding the
# personal dev team in project.yml.
cd ~/Developer/MonKeyboard
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
BUILD_NUM=$(git rev-list --count HEAD)

# No Apple ID is signed into Xcode on this Mac, so -allowProvisioningUpdates
# alone cannot mint the Oneline distribution cert/profiles. An App Store
# Connect API key (Admin role) placed at ~/.appstoreconnect/private_keys/
# AuthKey_<KEYID>.p8 provides the portal session instead. Key/issuer IDs are
# read from ~/.appstoreconnect/config (two lines: KEY_ID=… ISSUER_ID=…).
AUTH_ARGS=()
if [ -f ~/.appstoreconnect/config ]; then
  source ~/.appstoreconnect/config
  AUTH_ARGS=(-authenticationKeyPath ~/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8
             -authenticationKeyID $KEY_ID
             -authenticationKeyIssuerID $ISSUER_ID)
fi
ARCHIVE=/tmp/mkb-archive/MonKeyboard.xcarchive
EXPORT_DIR=/tmp/mkb-archive/export
rm -rf /tmp/mkb-archive
mkdir -p /tmp/mkb-archive

cat > /tmp/mkb-archive/ExportOptions.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>export</string>
    <key>teamID</key>
    <string>C8F3N5TS8C</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>uploadSymbols</key>
    <true/>
</dict>
</plist>
EOF

xcodebuild -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates "${AUTH_ARGS[@]}" \
  DEVELOPMENT_TEAM=C8F3N5TS8C \
  CURRENT_PROJECT_VERSION=$BUILD_NUM archive > /tmp/mkb-device-build.log 2>&1
RC=$?
echo "archive exit: $RC" >> /tmp/mkb-device-build.log

if [ $RC -eq 0 ]; then
  xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" \
    -exportPath "$EXPORT_DIR" \
    -exportOptionsPlist /tmp/mkb-archive/ExportOptions.plist \
    -allowProvisioningUpdates "${AUTH_ARGS[@]}" >> /tmp/mkb-device-build.log 2>&1
  RC=$?
  echo "export exit: $RC" >> /tmp/mkb-device-build.log
fi

echo "build number: $BUILD_NUM" >> /tmp/mkb-device-build.log
echo "exit: $RC" >> /tmp/mkb-device-build.log
