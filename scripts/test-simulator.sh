#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Only seed and authorize a simulator created here. Never accept an existing UDID.
major=$(xcrun --sdk iphonesimulator --show-sdk-version | cut -d . -f 1)
runtime=$(xcrun simctl list runtimes available -j | jq -r --arg major "$major" '
  [.runtimes[] | select(.isAvailable and (.identifier | contains(".iOS-")))] as $ios |
  (($ios | map(select(.version | startswith($major + "."))) | last) // ($ios | last)).identifier')
udid=$(xcrun simctl create "PhotoPick Test" com.apple.CoreSimulator.SimDeviceType.iPhone-16 "$runtime")
trap 'xcrun simctl shutdown "$udid" || true; xcrun simctl delete "$udid"' EXIT
xcrun simctl boot "$udid"
xcrun simctl bootstatus "$udid" -b
mkdir -p DerivedData
fixture=$(mktemp -d DerivedData/fixture.XXXXXX)
xcrun simctl addmedia "$udid" App/Assets.xcassets/AppIcon.appiconset/iOS.png App/Assets.xcassets/Brand.imageset/Brand.png
# Short, silent movie of the empty simulator. No access to host media.
xcrun simctl io "$udid" recordVideo --codec=h264 "$fixture/demo.mp4" &
capture=$!
sleep 3
kill -INT "$capture"
wait "$capture" || true
xcrun simctl addmedia "$udid" "$fixture/demo.mp4"

build=(xcodebuild -project PhotoPick.xcodeproj -scheme PhotoPickiOS -destination "id=$udid"
       -derivedDataPath DerivedData/ios -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO)
"${build[@]}" build-for-testing
TEST_RUNNER_PHOTOPICK_DISPOSABLE=YES "${build[@]}" test-without-building -resultBundlePath "$fixture/Review.xcresult" | tee "$fixture/run.log"
grep -E 'testScreeningOnFreshSimulator.*passed' "$fixture/run.log"
