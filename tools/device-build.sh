#!/bin/zsh
cd ~/Developer/MonKeyboard
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
BUILD_NUM=$(git rev-list --count HEAD)
xcodebuild -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -configuration Release \
  -destination "platform=iOS,id=00008130-000E082A343A001C" \
  -allowProvisioningUpdates \
  CURRENT_PROJECT_VERSION=$BUILD_NUM build > /tmp/mkb-device-build.log 2>&1
RC=$?
echo "build number: $BUILD_NUM" >> /tmp/mkb-device-build.log
echo "exit: $RC" >> /tmp/mkb-device-build.log
