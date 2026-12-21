#!/bin/sh
# Xcode Cloud: cài XcodeGen và sinh project trước khi build.
set -e
brew install xcodegen
QTH_DEVELOPMENT_TEAM=599L37744U xcodegen generate
