# Install PhotoPick

[简体中文](INSTALL.md) · English

## iPhone quick start

1. Download the source archive and SHA256SUMS from the release. Check the downloaded archive with `shasum -a 256`, extract it, then open Terminal in the extracted source directory.
2. Install a full version of Xcode that supports the iPhone’s OS. Launch it once to finish setup. Sign in under Xcode → Settings → Accounts. Install XcodeGen (`brew install xcodegen` with Homebrew).
3. Pair the iPhone with the Mac, enable Developer Mode and unlock the phone. For an existing wireless pair, use the same local network.
4. Run the installation script below. It chooses a paired physical iPhone, signs for your team, verifies the profile and bundle, installs in place, reads back the version and launches the app.

```sh
./scripts/install-iphone.sh
```

For a first installation under a different team, choose a unique bundle identifier if the default is taken. Replace the example value with your own reverse-domain identifier.

```sh
PHOTOPICK_BUNDLE_ID=com.example.myphotopick ./scripts/install-iphone.sh
```

Use the same team and bundle ID on future updates. The script prints the profile expiration date. A free Personal Team profile lasts seven days. Run the same command again to renew. The unsigned IPA is a device build for local signing. The workflow above builds from the corresponding source archive.

## Pairing and first launch

- With Xcode 27 and iOS 27 or later, open Xcode → Open Developer Tool → Device Hub, choose Pair Nearby Device and leave the pairing window open. On the unlocked phone, open Settings → Privacy & Security → Developer Mode, select the Mac and confirm the pairing prompts. Follow the restart prompt when enabling Developer Mode.
- For a USB pair, connect the phone with a data cable, unlock it and trust the Mac. Once paired, keep the devices on the same Wi-Fi for wireless updates.
- If iOS requests trust for the developer, verify your own account under Settings → General → VPN & Device Management and confirm on the phone. Then open PhotoPick.
- Grant full Photos access. If another device has created `PhotoPick · 待删除` or `PhotoPick · 临时收藏`, wait for iCloud Photos to sync and bind the existing albums.

## Troubleshooting

| Symptom | What to check |
|---|---|
| Device unavailable or still pairing | Unlock the iPhone, check Developer Mode and the local network, then check Device Hub. USB can also establish the connection |
| Bundle registration failed | Use a unique ID for a new installation. Keep the original ID to renew an existing installation |
| Several iPhones or teams are available | Set `IPHONE_UDID` or `DEVELOPMENT_TEAM` locally for the install command |
| App already installed but launch was blocked | Check the on-device developer trust prompt and reopen the app |
| The free profile expired | Rerun the script using the same account, team and bundle ID |

Alternatively, run `xcodegen generate`, open PhotoPick.xcodeproj and choose the PhotoPickiOS scheme and your iPhone. Select your team and automatic signing, then Run. For the pairing and account requirements, see Apple’s [Device Hub documentation](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) and [developer account comparison](https://developer.apple.com/help/account/basics/about-your-developer-account/).

## Mac

1. Get the macOS-arm64.dmg or macOS-arm64.zip and SHA256SUMS from the [latest private release](https://github.com/chicogong/photo-pick/releases/latest).
2. In the download directory, run `shasum -a 256 PhotoPick-*-macOS-arm64.dmg` (use the corresponding filename for the ZIP). Compare the value with the line for that file in SHA256SUMS. If you downloaded all artifacts, run `shasum -a 256 -c SHA256SUMS`.
3. On an Apple Silicon Mac with macOS 14 or later, open the DMG, drag PhotoPick into Applications and eject the disk image. For the ZIP, extract PhotoPick.app and move it into Applications.
4. Launch the app and grant full Photos access. The downloaded app has an ad-hoc signature and is unnotarized. If Gatekeeper intervenes, verify the source and checksum. You can also build locally with `./scripts/local-mac.sh`. [Apple’s guide to opening Mac apps](https://support.apple.com/en-us/102445)

[First review and shortcuts](GUIDE.en.md)

## Share a release

Repository access is required to download this private release directly. Provide recipients with the app archive, corresponding source archive, license and SHA256SUMS. Personal signing profiles stay on the signing Mac. [GPL-3.0-only](../LICENSE)
