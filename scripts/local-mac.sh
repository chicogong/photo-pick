#!/usr/bin/env bash
# Native, ad-hoc signed development build for a Mac with Command Line Tools only.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/check-safety.sh
sdk=${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}
# CLT 27 can be missing SwiftUIMacros. Use the bundled 26 SDK if available.
if [[ -z "${SDKROOT:-}" && "$sdk" == */CommandLineTools/* && -d "$(dirname "$sdk")/MacOSX26.sdk" ]]; then
  sdk="$(dirname "$sdk")/MacOSX26.sdk"
fi
app="${BUILD_FOLDER:-DerivedData/local}/PhotoPick.app"
content="$app/Contents"
icons=DerivedData/local/PhotoPick.iconset
mkdir -p "$content/MacOS" "$content/Resources" "$icons"
flags=(-swift-version 5)
if [[ "$sdk" == *MacOSX26* ]]; then flags+=(-D LEGACY_PHOTOS_SDK); fi
swiftc "${flags[@]}" -O -sdk "$sdk" -target "$(uname -m)-apple-macosx14.0" \
  App/*.swift App/*/*.swift Sources/PhotoPickCore/*.swift -o "$content/MacOS/PhotoPick"
cp App/Assets.xcassets/AppIcon.appiconset/icon_*.png "$icons/"
iconutil -c icns "$icons" -o "$content/Resources/PhotoPick.icns"
cp LICENSE App/Assets.xcassets/Brand.imageset/Brand.png "$content/Resources/"
# Reuse the XcodeGen product settings; keep the two build paths in sync.
ruby -ryaml -rjson -e '
  config = YAML.load_file("project.yml")
  s = config["settings"]["base"].merge(config["targets"]["PhotoPickMac"]["settings"]["base"])
  puts JSON.generate({
    CFBundleIdentifier: s["PRODUCT_BUNDLE_IDENTIFIER"], CFBundleName: s["PRODUCT_NAME"],
    CFBundleDisplayName: s["PRODUCT_NAME"], CFBundleExecutable: s["PRODUCT_NAME"],
    CFBundleVersion: s["CURRENT_PROJECT_VERSION"].to_s, CFBundleShortVersionString: s["MARKETING_VERSION"],
    NSPhotoLibraryUsageDescription: s["INFOPLIST_KEY_NSPhotoLibraryUsageDescription"],
    CFBundlePackageType: "APPL", CFBundleIconFile: "PhotoPick.icns",
    NSHighResolutionCapable: true, LSMinimumSystemVersion: config["options"]["deploymentTarget"]["macOS"]
  })
' | plutil -convert xml1 -o "$content/Info.plist" -
codesign --force --sign - --entitlements App/Platform/Mac.entitlements "$app"
codesign --verify --strict "$app"
printf '%s/%s\n' "$PWD" "$app"
