# PhotoPick architecture

[简体中文](ARCHITECTURE.md) · [User guide](GUIDE.en.md) · [Test scope](ACCEPTANCE.en.md)

| Location | Responsibility |
|---|---|
| App/Library | Album tree, bindings, per-source resume bookmarks, current decision and verified PhotoKit membership |
| App/Browser | SwiftUI review screen, lazy thumbnail grid, settings and the write-free gesture practice area |
| App/Platform | Native iPhone paging, single-finger vertical tracking, Mac keyboard, mouse and trackpad handling |
| App/Media | Photo requests, a bounded window of neighboring previews, visible video playback and resource details |
| Sources/PhotoPickCore | Cursor and input rules, the marking gate, grid geometry, compatibility APIs and progress storage |
| Tests and scripts | Core tests, synthetic iPhone fixtures, Mac probes, build and release tooling |

## A review decision

An album supplies a lazy PhotoKit fetch result sorted by creation date. Each change of the displayed item advances its interaction generation. A photo is eligible for marking after an identity-matched preview is visible. A video requires a rendered first frame. The model locks concurrent writes, checks permission, destination album, asset revision, membership and favorite protection. After a PhotoKit change, it reads membership back before recording a decision or advancing the cursor. The app only modifies references in the two explicitly bound regular albums.

The current source keeps up to 20 undoable marks and keeps. Each source has its own local bookmark. Finishing a pass stores its last anchor and a compact digest per 128 ordered identifiers and modification dates. On a later visit this can distinguish an appended tail from an earlier changed section. Bookmarks from older versions retain anchor-based resume.

## Interaction and media

On iPhone, UIScrollView handles horizontal tracking and native deceleration. Only the center page owns a player. A separate recognizer measures a vertical stroke from touch-down. The live view and the practice area use the same MarkPull rules for direction, distance, velocity and canceling on retreat. The practice area has no library write dependency.

Existing previews can unlock photo review before a detail upgrade. Offscreen thumbnails cancel local requests. The live review holds at most three neighbor slots. On a suitable Wi-Fi path, iPhone can start one speculative display request after the current image or video is ready. A video neighbor uses the still-image API. Changing the target or network policy cancels the request and invalidates late callbacks. iCloud delivery and actual network bytes are controlled by Photos.

The Mac handles Fn taps, D, navigation keys and mouse actions in the active review window. Hold to mark is opt-in on both platforms. A verified write arms at most one subsequent timer. Release, loss of focus or an unavailable preview stops further submissions.

## Distribution

XcodeGen derives both apps from project.yml. The release packager builds from the Git source archive and produces an ad-hoc signed Apple Silicon Mac app in DMG and ZIP, an unsigned physical iPhone IPA, the source archive and checksums. Only the static product pages and their selected synthetic images are sent to the private landing-page host. [Release workflow](RELEASING.md)
