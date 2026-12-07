#!/usr/bin/env bash
# Build for the physical iPhone SDK. Use Xcode locally for signing. No Apple secrets in CI.
set -euo pipefail
cd "$(dirname "$0")/.."
out=DerivedData/device
xcodebuild -project PhotoPick.xcodeproj -scheme PhotoPickiOS -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$out" CODE_SIGNING_ALLOWED=NO build
app="$out/Build/Products/Release-iphoneos/PhotoPick.app"
test "$(plutil -extract DTPlatformName raw "$app/Info.plist")" = iphoneos
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = com.chicogong.photopick.ios
xcrun lipo "$app/PhotoPick" -verify_arch arm64
stage=$(mktemp -d "$out/package.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/PhotoPick.app"
ditto -c -k --norsrc --keepParent "$stage/Payload" "$stage/PhotoPick-unsigned.ipa"
mv "$stage/PhotoPick-unsigned.ipa" "$out/PhotoPick-unsigned.ipa"
shasum -a 256 "$out/PhotoPick-unsigned.ipa"
