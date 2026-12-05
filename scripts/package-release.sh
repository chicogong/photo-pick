#!/usr/bin/env bash
# Build a local distribution with the modern Photos SDK. No upload or personal signing.
set -euo pipefail
cd "$(dirname "$0")/.."
test "$(uname -m)" = arm64
test "$(xcrun --sdk iphoneos --show-sdk-version | cut -d . -f 1)" -ge 27
test "$(xcrun --sdk macosx --show-sdk-version | cut -d . -f 1)" -ge 27
unset SDKROOT
version=$(ruby -ryaml -e 'puts YAML.load_file("project.yml").dig("settings","base","MARKETING_VERSION")')
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
dst=DerivedData/releases/v$version
test ! -e "$dst" || { echo "输出目录已存在，未覆盖 $dst" >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo 'Commit the release sources before packaging.' >&2; exit 1; }
mkdir -p DerivedData/releases
stage=$(mktemp -d DerivedData/releases/.package.XXXXXX)
./scripts/check-safety.sh
xcodegen generate
BUILD_FOLDER="DerivedData/$version" ./scripts/local-mac.sh
./scripts/device-ipa.sh
mac=DerivedData/$version/PhotoPick.app
xcrun lipo "$mac/Contents/MacOS/PhotoPick" -verify_arch arm64
ditto -c -k --norsrc --keepParent "$mac" "$stage/PhotoPick-$version-macOS-arm64.zip"
cp DerivedData/device/PhotoPick-unsigned.ipa "$stage/PhotoPick-$version-iOS-unsigned.ipa"
verify=$(mktemp -d DerivedData/check.XXXXXX)
ditto -x -k "$stage"/*.zip "$verify"
codesign --verify --strict --deep "$verify/PhotoPick.app"
diff -qr "$mac" "$verify/PhotoPick.app"
python3 - "$stage" "$version" <<'PY'
import pathlib, plistlib, sys, zipfile
folder, version = pathlib.Path(sys.argv[1]), sys.argv[2]
license_text = pathlib.Path('LICENSE').read_bytes()
builds = set()
for platform, ext, path in [('ios', 'ipa', 'Payload/PhotoPick.app/'),
                            ('mac', 'zip', 'PhotoPick.app/Contents/')]:
    with zipfile.ZipFile(next(folder.glob('*.'+ext))) as z:
        assert z.testzip() is None
        assert not any(name.endswith(('.mobileprovision','.provisionprofile','.p12','.jpg','.mp4'))
                       for name in z.namelist())
        assert z.read(path + ('Resources/' if platform == 'mac' else '') + 'LICENSE') == license_text
        info = plistlib.loads(z.read(path+'Info.plist'))
        assert info['CFBundleIdentifier'] == 'com.chicogong.photopick.'+platform
        assert info['CFBundleShortVersionString'] == version
        builds.add(info['CFBundleVersion'])
        if platform == 'ios':
            assert info['DTPlatformName'] == 'iphoneos' and int(info['DTPlatformVersion'].split('.')[0]) >= 27
assert len(builds) == 1
PY
git archive --format=tar.gz --prefix="PhotoPick-$version/" --output="$stage/PhotoPick-$version-source.tar.gz" HEAD
(cd "$stage" && shasum -a 256 *.ipa *.zip *.tar.gz > SHA256SUMS && shasum -a 256 -c SHA256SUMS)
mv "$stage" "$dst"
echo "$dst"
