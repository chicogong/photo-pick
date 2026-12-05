#!/usr/bin/env bash
# Uses Xcode's logged-in account. All signing material stays outside tracked files.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."

[[ -z "${CI:-}" ]] || { echo 'Local signing only.' >&2; exit 1; }
./scripts/check-safety.sh
udid=$(xcrun devicectl list devices -j - 2>/dev/null | python3 -c '
import json, os, sys
phones = set()
for device in json.load(sys.stdin)["result"]["devices"]:
    p = device.get("properties", {})
    hw = p.get("hardware", device.get("hardwareProperties", {}))
    conn = p.get("connection", device.get("connectionProperties", {}))
    state = p.get("state", device.get("deviceProperties", {}))
    mode = state.get("developerModeStatus")
    enabled = "enabled" in mode if isinstance(mode, dict) else mode == "enabled"
    if (hw.get("deviceType", "").lower() == "iphone" and hw.get("reality") == "physical"
        and conn.get("pairingState") == "paired" and enabled
        and conn.get("transportType") and hw.get("udid")):
        phones.add(hw["udid"])
requested = os.environ.get("IPHONE_UDID")
if requested: phones.intersection_update([requested])
if len(phones) != 1:
    sys.exit("请在 Device Hub 配对并解锁一部启用开发者模式的 iPhone。多部手机请设置 IPHONE_UDID。")
print(phones.pop())')
team=${DEVELOPMENT_TEAM:-}
if [[ -z "$team" ]]; then
  team=$(defaults export com.apple.dt.Xcode - | python3 -c '
import sys, plistlib
teams = plistlib.loads(sys.stdin.buffer.read()).get("IDEProvisioningTeamByIdentifier", {})
ids = {t["teamID"] for ts in teams.values() for t in ts if t.get("isFreeProvisioningTeam")}
if len(ids) != 1:
    sys.exit("请先登录 Xcode，并用 DEVELOPMENT_TEAM 指定自己的团队。")
print(ids.pop())')
fi
[[ "$team" =~ ^[A-Z0-9]{10}$ ]] || { echo 'Invalid team ID' >&2; exit 1; }

bundle=${PHOTOPICK_BUNDLE_ID:-com.chicogong.photopick.ios}
[[ "$bundle" =~ ^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$ ]] || { echo 'Invalid bundle identifier' >&2; exit 1; }
xcodegen generate
out=DerivedData/personal-ios
mkdir -p "$out"
# Rebuild this local output to avoid stale seals when Xcode re-thins Assets.car.
# This only cleans build products. Upgrade the iPhone app in place.
xcodebuild -project PhotoPick.xcodeproj -scheme PhotoPickiOS -configuration Release \
  -destination "id=$udid" -derivedDataPath "$out" DEVELOPMENT_TEAM="$team" PRODUCT_BUNDLE_IDENTIFIER="$bundle" CODE_SIGN_STYLE=Automatic \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration clean build >"$out/build.log" 2>&1 || {
    echo "签名或构建失败，请在本机查看 $out/build.log。" >&2
    exit 1
  }
app="$out/Build/Products/Release-iphoneos/PhotoPick.app"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = "$bundle"
codesign --verify --deep --strict "$app"
security cms -D -i "$app/embedded.mobileprovision" | python3 -c '
import sys, datetime, plistlib
p = plistlib.loads(sys.stdin.buffer.read())
udid, team, bundle = sys.argv[1:]
expiry = p["ExpirationDate"].replace(tzinfo=datetime.timezone.utc)
if not (udid in p["ProvisionedDevices"] and team in p["TeamIdentifier"]
        and p["Entitlements"]["application-identifier"].endswith("." + bundle)
        and expiry > datetime.datetime.now(datetime.timezone.utc)):
    sys.exit("签名与手机、团队或应用不匹配，或已到期。")
print("签名到期", expiry.astimezone().isoformat())' "$udid" "$team" "$bundle"
xcrun devicectl device install app --device "$udid" "$app"
xcrun devicectl device info apps --device "$udid" --bundle-id "$bundle" -j - | python3 -c '
import json, plistlib, sys
with open(sys.argv[1], "rb") as f:
    expected = plistlib.load(f)
apps = json.load(sys.stdin)["result"]["apps"]
if not any(a.get("bundleIdentifier") == expected["CFBundleIdentifier"]
           and a.get("version") == expected["CFBundleShortVersionString"]
           and a.get("bundleVersion") == expected["CFBundleVersion"] for a in apps):
    sys.exit("手机未返回预期版本，安装未确认。")
print("iPhone 已安装 PhotoPick", expected["CFBundleShortVersionString"], "构建", expected["CFBundleVersion"])' "$app/Info.plist"
if ! xcrun devicectl device process launch --device "$udid" "$bundle"; then
  echo '已安装，启动未确认。请解锁手机，若系统提示未信任开发者，请在手机上核对并信任自己的账户后打开。' >&2
  exit 1
fi
