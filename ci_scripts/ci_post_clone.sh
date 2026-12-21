#!/bin/sh
# Xcode Cloud: cài XcodeGen và sinh project trước khi build.
# Xcode Cloud chạy script với thư mục làm việc là ci_scripts/, nên phải về gốc repo trước.
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"
brew install xcodegen
QTH_DEVELOPMENT_TEAM=599L37744U xcodegen generate
