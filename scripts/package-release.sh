#!/usr/bin/env bash
# Package one committed tree with the modern Photos SDK. Signing uses a local ad-hoc identity.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -m)" = arm64
test "$(xcrun --sdk iphoneos --show-sdk-version | cut -d . -f 1)" -ge 27
test "$(xcrun --sdk macosx --show-sdk-version | cut -d . -f 1)" -ge 27
unset SDKROOT
[[ -z "$(git status --porcelain)" ]] || { echo 'Commit the release sources before packaging.' >&2; exit 1; }
sha=$(git rev-parse HEAD)
version=$(python3 scripts/release.py version)
dst="DerivedData/releases/v$version"
test ! -e "$dst" || { echo "Output already exists: $dst" >&2; exit 1; }
mkdir -p DerivedData/releases
stage=$(mktemp -d DerivedData/releases/.package.XXXXXX)
work=$(mktemp -d DerivedData/release-work.XXXXXX)
stage=$(cd "$stage" && pwd)
work=$(cd "$work" && pwd)
app="$work/PhotoPick-$version/DerivedData/mac/PhotoPick.app"
cleanup() { rm -rf -- "$stage" "$work"; }
trap cleanup EXIT

base="PhotoPick-$version"
git archive --format=tar.gz --prefix="$base/" --output="$stage/$base-source.tar.gz" "$sha"
tar -xzf "$stage/$base-source.tar.gz" -C "$work"
(
    cd "$work/$base"
    ./scripts/check-safety.sh
    BUILD_FOLDER=DerivedData/mac ./scripts/local-mac.sh
    xcodegen generate
    ./scripts/device-ipa.sh
    cp DerivedData/device/PhotoPick-unsigned.ipa "$stage/$base-iOS-unsigned.ipa"
)
xcrun lipo "$app/Contents/MacOS/PhotoPick" -verify_arch arm64
codesign --verify --strict --deep "$app"
ditto -c -k --norsrc --keepParent "$app" "$stage/$base-macOS-arm64.zip"
mkdir "$work/disk" "$work/unzipped"
ditto "$app" "$work/disk/PhotoPick.app"
ln -s /Applications "$work/disk/Applications"
hdiutil create -quiet -volname PhotoPick -format UDZO -srcfolder "$work/disk" "$stage/$base-macOS-arm64.dmg"
ditto -x -k "$stage/$base-macOS-arm64.zip" "$work/unzipped"
codesign --verify --strict --deep "$work/unzipped/PhotoPick.app"
diff -qr "$app" "$work/unzipped/PhotoPick.app"
(cd "$stage" && export LC_ALL=C && shasum -a 256 "$base"-* > SHA256SUMS)
python3 scripts/release.py verify --directory "$stage" --commit "$sha"
# rename(2) refuses an existing nonempty release directory, including one created by a concurrent run.
python3 - "$stage" "$dst" <<'PY'
import os, sys
os.rename(sys.argv[1], sys.argv[2])
PY
echo "$dst"
