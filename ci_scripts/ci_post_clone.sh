#!/bin/sh
# Xcode Cloud: cài XcodeGen và sinh project trước khi build.
# Xcode Cloud chạy custom script với thư mục làm việc là ci_scripts/,
# nên phải về thư mục gốc repo trước khi chạy xcodegen.
set -e
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "${CI_PRIMARY_REPOSITORY_PATH:-$(dirname "$SCRIPT_DIR")}"

# Giữ lần cài Homebrew nhanh và ổn định, không tự cập nhật toàn bộ brew.
export HOMEBREW_NO_AUTO_UPDATE=1
brew install xcodegen

QTH_DEVELOPMENT_TEAM=599L37744U xcodegen generate

# Nếu repo có Package.resolved ở gốc, đặt vào project vừa sinh để
# Xcode Cloud dùng đúng phiên bản Swift package đã chốt.
if [ -f Package.resolved ]; then
  RESOLVED_DIR="QuayTapHoa.xcodeproj/project.xcworkspace/xcshareddata/swiftpm"
  mkdir -p "$RESOLVED_DIR"
  cp Package.resolved "$RESOLVED_DIR/Package.resolved"
fi

# Kiểm chứng project + scheme dùng chung đã sinh ra; thiếu là dừng ngay
# tại post-clone thay vì để build lỗi khó hiểu ở bước sau.
test -f QuayTapHoa.xcodeproj/project.pbxproj
test -f QuayTapHoa.xcodeproj/xcshareddata/xcschemes/QuayTapHoa.xcscheme
echo "ci_post_clone: da sinh QuayTapHoa.xcodeproj + scheme QuayTapHoa"
