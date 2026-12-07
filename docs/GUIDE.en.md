# Review photos with PhotoPick

[简体中文](GUIDE.md) · [Installation](INSTALL.en.md) · [Overview](../README.en.md)

The app uses Simplified Chinese. The labels below match what appears on screen.

## Your first album

1. Grant full Photos access. Create or explicitly bind the unique regular album `PhotoPick · 待删除` (pending removal). If you already created it on another device, let iCloud Photos sync and choose **使用已有相簿** (use existing album).
2. Expand a folder or search for an album. Open the grid and pick any thumbnail as a starting point. **定位** jumps to an item by number.
3. Press Space or swipe left to keep a shot. Tap **临时收藏** to set it aside for comparison and stay on that item. To flag a candidate for removal, press D or swipe up and release when **松手标记** appears.
4. Open the tray count to review the candidates. Choose **保留这张** (keep this item), or select several in the grid and choose **保留所选** (keep selection), to remove their marks. To reclaim space, open the same album in Apple Photos, review the selection and confirm deletion there.

## Controls

| Action | Mac | iPhone |
|---|---|---|
| Keep and advance | Space | Swipe left or tap 保留 |
| Mark for removal | D, short Fn tap, or click the main image | Swipe up or tap 待删除 |
| Browse adjacent items | Arrow keys, wheel or side previews. Right-click advances | Swipe right for the previous item, swipe left to keep and advance |
| Open the grid | Two-finger swipe down or grid button | Swipe down or tap the grid button |
| Toggle a temporary bookmark | T or bookmark button | 临时收藏 below the main image |
| Undo one decision | ⌘Z or Undo | 撤销 |
| Remove a mark in the pending album | K or Keep this item | 保留这张 |
| Play/pause or mute | P, M or player controls | Player controls |

Fn availability depends on macOS keyboard settings. On Mac the center image and side previews perform different actions. A center click marks the item. A side preview navigates.

## Adjust the controls

Open Settings with ⌘, on Mac or the gear on iPhone. **上滑标记距离** sets upward travel from 8 to 72 points (default 16). Move the slider left for a shorter stroke, then try the practice area underneath it. During review, release at **松手标记** to mark or pull back to cancel.

Hold to mark is off by default. Enable **长按连续标记**, then hold D, the main image or the mark button on Mac, or hold the mark button on iPhone. The first mark starts after about 0.65 seconds. Choose 0.5, 0.8 or 1.2 seconds between items. Release to stop future marks. You can undo a submitted mark. A protected favorite, an unavailable preview or a changed album stops the run.

## Bookmarks, review and undo

- On first use, bind `PhotoPick · 临时收藏` (temporary bookmarks). Apple Photos manages system favorites. With protection on, both system favorites and locally bound temporary bookmarks are protected.
- Undo reverses the last 20 marks and keeps in the current album, one at a time. Paging and opening the grid retain this history. Switching sources, restarting the album or quitting clears it.
- PhotoPick changes membership in the two dedicated albums. iCloud Photos syncs the albums when enabled. Resume positions, preferences and album bindings are local to each device.

## Resume, inspect and play

Reopen an album to resume from its bookmark. **已到末尾** means you reached the end, including when you jumped to the last thumbnail. Continue with newly appended items or revisit the first changed section. **从头浏览** restarts and skips items already marked for removal.

Tap the info bar for dimensions, date, filename and video duration. Original resource size requires OS 27+, a matching SDK and complete size metadata from Photos. Otherwise the app shows **大小未知** (size unknown). Live Photos display a still frame.

Videos play in a loop with sound. Marking becomes available after the first frame. On suitable Wi-Fi, iPhone can load one adjacent display preview ahead of you. For video, it requests a still. An uncached iCloud item may take time to appear. Use progress, retry or continue browsing. The grid requests local thumbnails for visible items.

[Performance measurements and test scope](ACCEPTANCE.en.md)
