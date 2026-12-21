#!/bin/sh
# Xcode Cloud: đặt CURRENT_PROJECT_VERSION = số build của Xcode Cloud
# để mỗi bản tải lên TestFlight có số build duy nhất, không trùng bản cũ.
set -e
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "${CI_PRIMARY_REPOSITORY_PATH:-$(dirname "$SCRIPT_DIR")}"

if [ -n "$CI_BUILD_NUMBER" ]; then
  PBXPROJ="QuayTapHoa.xcodeproj/project.pbxproj"
  grep -q "CURRENT_PROJECT_VERSION = " "$PBXPROJ"
  # BSD sed của macOS; thay mọi CURRENT_PROJECT_VERSION để app và
  # widget extension luôn cùng một số build.
  sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*/CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER/g" "$PBXPROJ"

  # Kiểm chứng đã đóng dấu thật: mọi dòng phải là CI_BUILD_NUMBER.
  # Không khớp mẫu là dừng ngay, tránh tải lên bản trùng số build.
  if grep -E "CURRENT_PROJECT_VERSION = [0-9]+" "$PBXPROJ" | grep -qv "CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER;"; then
    echo "ci_pre_xcodebuild: CURRENT_PROJECT_VERSION chua dong nhat = $CI_BUILD_NUMBER" >&2
    exit 1
  fi
  echo "ci_pre_xcodebuild: CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER"
fi
