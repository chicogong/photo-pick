<p align="center"><img src="App/Assets.xcassets/Brand.imageset/Brand.png" width="84" alt="PhotoPick"></p>
<h1 align="center">PhotoPick</h1>
<p align="center"><strong>Pick. Keep. Move on.</strong><br>Review your Apple Photos library on Mac and iPhone.</p>
<p align="center"><a href="https://github.com/chicogong/photo-pick/releases/latest"><img src="docs/images/release-badge.svg" alt="PhotoPick 0.9.4 release"></a> <img src="docs/images/project-badges.svg" alt="macOS 14+ · iOS 17+ · SwiftUI · GPL-3.0-only"></p>
<p align="center"><a href="README.md">简体中文</a> · English · <a href="https://photopick-chicogong.chicogong.chatgpt.site/en.html">Product page</a> · <a href="docs/GUIDE.en.md">User guide</a> · <a href="https://github.com/chicogong/photo-pick/releases/latest">Downloads</a></p>

![PhotoPick on Mac, with the current photograph between two adjacent previews](docs/images/mac-review.jpg)

Work through a burst or a shoot one photo at a time. Keep the shots you like, bookmark the maybes, and gather removal candidates in one album for a second look. PhotoPick works directly with Apple Photos. It is free for personal use and requires no PhotoPick account.

## Why PhotoPick

- **Stay with the image.** Review with a keyboard, mouse or trackpad on Mac and native swipe paging on iPhone. Adjust the upward marking distance and try it in Settings. Start anywhere in the thumbnail grid.
- **Change your mind.** Favorite protection is on by default. Undo the last 20 marks or keeps in the current album. Unmark one candidate or a selection during review. You make the final decision to delete originals in Apple Photos.
- **Finish another day.** Each album remembers its own position on the device. Browse folders, albums and supported system categories. The two regular review albums can sync through iCloud Photos.

## Downloads and installation

| Goal | File | What to do |
|---|---|---|
| Apple Silicon Mac, macOS 14+ | macOS **DMG** or **ZIP** | Open the DMG and drag PhotoPick into Applications, or extract the ZIP. The app has an ad-hoc signature and is unnotarized |
| iPhone, iOS 17+ | **source.tar.gz** | On a Mac with Xcode and XcodeGen, pair the iPhone and run `./scripts/install-iphone.sh` with your own Apple Account |
| Inspect or sign the device build | **iOS-unsigned.ipa** | A valid development signature is required |
| Verify your download | **SHA256SUMS** | Compare the SHA-256 digest. The source archive includes the full GPL version 3 license |

Private GitHub downloads require repository access. The app interface currently uses Simplified Chinese. [Download the latest release](https://github.com/chicogong/photo-pick/releases/latest) · [Installation, pairing and renewal](docs/INSTALL.en.md)

## First review

1. Grant full Photos access, then create or bind `PhotoPick · 待删除` (pending removal). If another device already created it, wait for iCloud Photos to sync and bind the existing album.
2. Choose a source album. On Mac, press Space to keep, D to mark and T to bookmark. On iPhone, swipe left to keep, release an upward swipe at **松手标记** to mark, and swipe down for the grid.
3. Open the tray to review candidates. **保留这张** keeps the item and clears its mark. When you want to remove originals, confirm the selection in Apple Photos.

<p align="center">
  <img src="docs/images/iphone-review.jpg" width="29%" alt="Full-photo review and temporary bookmarks on iPhone">
  <img src="docs/images/iphone-pending.jpg" width="29%" alt="Reviewing a synthetic candidate in the pending album">
  <img src="docs/images/iphone-settings.jpg" width="29%" alt="Marking distance and the practice area in Settings">
</p>

The screenshots show synthetic landscapes in a Mac demo window and an isolated iPhone simulator. [Controls, video and resume behavior](docs/GUIDE.en.md) · [Chinese guide](docs/GUIDE.md)

## Development and project history

Built with SwiftUI, PhotoKit and AVFoundation. Run `./scripts/build.sh` with Xcode 16+ and XcodeGen, then `./scripts/test-simulator.sh` for a fresh isolated simulator. Release packaging requires Xcode 27+.

[Architecture](docs/ARCHITECTURE.en.md) · [Performance and test scope](docs/ACCEPTANCE.en.md) · [Version history](CHANGELOG.md) · [Release maintenance](docs/RELEASING.md) · [GPL-3.0-only](LICENSE)
