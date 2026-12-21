#!/bin/sh
# Xcode Cloud: cài XcodeGen, sinh project và đặt Package.resolved trước khi build.
# Xcode Cloud chạy script với thư mục làm việc là ci_scripts/, nên phải về gốc repo trước.
# Xcode Cloud tắt tự phân giải package nên bắt buộc có Package.resolved trong project.
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"
brew install xcodegen
QTH_DEVELOPMENT_TEAM=599L37744U xcodegen generate
mkdir -p QuayTapHoa.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
cp Package.resolved QuayTapHoa.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
