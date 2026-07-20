#!/bin/zsh
cd ~/Developer/MonKeyboard
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project MonKeyboard.xcodeproj -scheme MonKeyboard \
  -configuration Release \
  -destination "platform=iOS,id=00008130-000E082A343A001C" \
  -allowProvisioningUpdates build > /tmp/mkb-device-build.log 2>&1
echo "exit: $?" >> /tmp/mkb-device-build.log
