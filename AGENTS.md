# PhotoPick coding rules

- Never delete photo/video originals, never edit resources/metadata, never mutate any ordinary album other than the two explicitly bound PhotoPick albums (待删除 and 临时收藏). No private APIs, Photos database access, AppleScript automation, network uploads, or persistent thumbnails.
- Only create a dedicated ordinary album and add/remove its asset references. Identity must be the currently rendered asset ID, bound to an interaction generation. Fail closed for late callbacks, permissions, unknown ID, and transaction failure. No held-key repeats or Fn chord triggers. Keep favorites protection on by default.
- User experience: Fn/D or iOS up swipe marks and advances; Space/left swipe keeps and advances. Videos autoplay with audio and loop, old player stops on navigation. Preserve album hierarchy. No backend.
- Run swift test and safety scan on every change. Build both Xcode targets and use disposable test libraries before production. Never test destructive operations on the owner's actual library. Keep repository PRIVATE. Do not turn a CI result into a claim of real-device validation.
- Priorities: fix Apple SDK typechecking/build first, then prove PhotoKit write behavior and Fn on real Mac, gestures/video on iPhone, iCloud mapping and 100k performance. Review docs/ACCEPTANCE.md. Do not expand scope without user request.
