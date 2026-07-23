#!/bin/zsh
cd ~/Developer/MonKeyboard
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
BUILD_NUM=$(git rev-list --count HEAD)

# Provision under the Oneline team via the ASC API key — the login keychain's
# account credential is ACL'd to Xcode.app and unreachable from this LaunchAgent
# context, so key auth is what lets headless xcodebuild mint dev profiles.
AUTH_ARGS=()
if [ -f ~/.appstoreconnect/config ]; then
  source ~/.appstoreconnect/config
  AUTH_ARGS=(-authenticationKeyPath ~/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8
             -authenticationKeyID $KEY_ID
             -authenticationKeyIssuerID $ISSUER_ID)
fi

xcodebuild -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -configuration Release \
  -destination "platform=iOS,id=00008130-000E082A343A001C" \
  -allowProvisioningUpdates "${AUTH_ARGS[@]}" \
  CURRENT_PROJECT_VERSION=$BUILD_NUM build > /tmp/mkb-device-build.log 2>&1
RC=$?
echo "build number: $BUILD_NUM" >> /tmp/mkb-device-build.log
echo "exit: $RC" >> /tmp/mkb-device-build.log
