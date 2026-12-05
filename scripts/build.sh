#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -s) == Darwin ]] || { echo 'Apple app build requires macOS and Xcode.' >&2; exit 1; }
command -v xcodegen >/dev/null || { echo 'Install XcodeGen: brew install xcodegen' >&2; exit 1; }
xcodegen generate
./scripts/check-safety.sh
swift test
xcodebuild -project SwipeClean.xcodeproj -scheme SwipeCleanMac -destination 'generic/platform=macOS' -derivedDataPath DerivedData/mac CODE_SIGNING_ALLOWED=NO build
xcodebuild -project SwipeClean.xcodeproj -scheme SwipeCleaniOS -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData/ios CODE_SIGNING_ALLOWED=NO build
