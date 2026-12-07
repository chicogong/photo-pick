# Test coverage and performance

[简体中文与历次详细数据](ACCEPTANCE.md) · [Architecture](ARCHITECTURE.en.md) · [Release history](../CHANGELOG.md)

## What we exercise

| Area | Evidence and scope |
|---|---|
| Core review rules | Swift package tests cover cursor boundaries, grid indices, gesture intent, adjustable marking distance, cancellation and legacy bookmark formats |
| iPhone review | A fresh, disposable simulator is seeded with fixtures. UI tests exercise authorization, album binding, navigation, protected bookmarks, undo, long press, grid selection, video controls, review and batch unmarking |
| Photo safety | The membership test submits 100 marks, attempts stale or duplicate actions, interleaves undo, and verifies the complete pending-album ID set. It also checks the inventory, favorite flags, dates and dimensions. Original file bytes are outside this comparison |
| Cloud behavior | A recording image manager simulates missing local pixels, Wi-Fi policy changes, canceled requests and late deliveries. The real network is outside this test |
| Mac | A native input probe uses a dedicated test window. The virtual grid probe visits a selected row in a 100,000-index model and counts loaded previews |
| Release artifacts | The packager checks bundle IDs, versions, licenses, archive integrity and checksums. It mounts the DMG read-only and compares the bundled Mac app against the ZIP. The publisher verifies GitHub’s asset digests |

## Version 0.9.4, build 13

Both Apple targets built locally, the safety scan passed and all 26 core tests passed. A fresh iPhone simulator passed the end-to-end UI test and five PhotoKit tests. The median and P95 across 100 marks with membership readback were 24 and 42 ms. Across 1,000 switches between two available previews, P95 until the model had the matching image was 0.325 ms. The process footprint sampled every 200 switches was 50 MiB each time. The four iPhone screenshots come from the passing UI run. Physical display latency and cold iCloud delivery need separate measurements.

The isolated Mac input window passed a complete hold, release, drag and focus-loss run. During other repeats the window lost foreground focus mid-press and marking stopped as designed. The probe now reports an interrupted run with exit code 75. The 100,000-index virtual grid visited 64 indices, requested 48 previews and peaked at 48 live 256-pixel images.

## How to interpret the numbers

On the local 0.9.3 simulator, 1,000 switches between two already available previews yielded 0.34 ms P95 until the matching preview was available to the model. Process footprint was 66 MiB at all five sampling points. The single-mark and membership-readback P95 was 44 ms on that run. These measure different stages of the review. Neither measures an uncached iCloud download or full-screen time to display on a physical phone.

In the 0.9.3 UI regression, a 12-point slow stroke marked a photo with the threshold set to 8 points. A 22-point stroke at the 72-point setting left the count unchanged. Practice gestures did not write to Photos, and relaunch restored the selected distance. The app was installed and launched on the paired iPhone during that release.

A recording on 0.9.0 observed five PhotoPick animation hitches with a maximum of 41.67 ms. Another 0.9.1 recording showed less activity, so these traces do not establish a speedup ratio. Cold iCloud delivery, cross-device concurrency, audio routes and a real 100,000-item library still require separate device runs.

## Reproduce locally

Run `./scripts/build.sh`, `./scripts/test-simulator.sh`, `./scripts/test-mac-input.sh` and `./scripts/test-mac-grid.sh` on a Mac with the required SDKs. Use the test result bundles and the source tag to interpret a specific run. The source safety scan is a heuristic check for forbidden mutation and upload primitives. See the [Chinese acceptance record](ACCEPTANCE.md) for historical run details.
