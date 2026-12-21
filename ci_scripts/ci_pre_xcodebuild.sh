#!/bin/sh
# Xcode Cloud: đặt CURRENT_PROJECT_VERSION = số build của Xcode Cloud để không trùng bản đã tải lên.
set -e
if [ -n "$CI_BUILD_NUMBER" ]; then
  sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*/CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER/g" "$CI_PRIMARY_REPOSITORY_PATH/QuayTapHoa.xcodeproj/project.pbxproj"
fi
