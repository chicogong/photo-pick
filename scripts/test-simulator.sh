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
mkdir -p DerivedData
fixture=$(mktemp -d DerivedData/fixture.XXXXXX)
build=(xcodebuild -project PhotoPick.xcodeproj -scheme PhotoPickiOS -destination "id=$udid"
       -derivedDataPath DerivedData/ios -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO)
"${build[@]}" build-for-testing
xcrun simctl bootstatus "$udid" -b
xcrun simctl addmedia "$udid" App/Assets.xcassets/AppIcon.appiconset/iOS.png App/Assets.xcassets/Brand.imageset/Brand.png Tests/Fixtures/sunset.mp4
swift Tests/Fixtures/landscapes.swift "$fixture"
xcrun simctl addmedia "$udid" "$fixture"/*.jpg
TEST_RUNNER_PHOTOPICK_DISPOSABLE=YES "${build[@]}" test-without-building -only-testing:SimulatorTests -resultBundlePath "$fixture/Review.xcresult" | tee "$fixture/run.log"
grep -E 'testScreeningOnFreshSimulator.*passed' "$fixture/run.log"

TEST_RUNNER_PHOTOPICK_DISPOSABLE=YES TEST_RUNNER_PHOTOPICK_TEST_UDID="$udid" \
  "${build[@]}" test-without-building -only-testing:AlbumIntegrityTests | tee "$fixture/membership.log"
grep -E 'testExactMembershipAfterRapidMarks.*passed' "$fixture/membership.log"
