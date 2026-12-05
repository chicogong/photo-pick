# Acceptance / 验收

Status: core test and syntax parsing done; all Apple platform checks pending. First use a disposable Mac System Photo Library and iOS simulator / dedicated test device, no real personal library.

| Check | Expected | Status |
|---|---|---|
| Swift core tests | stale callbacks, repeated press, Fn chord/long hold, 100k lazy cursor pass | Linux: 8 passed |
| Forbidden API scan | no original deletion/edit/upload API | local passed |
| macOS build | XcodeGen + Xcode build succeeds | pending |
| iOS simulator build | Xcode build succeeds | pending |
| Auth denied / limited | mark disabled, no accidental write | pending |
| Fn and D | Fn release/D once adds exact displayed asset, auto advances; long Fn/Fn combination never marks | pending |
| Focus / alert / app background | no keyboard mark outside active browser; no stale video audio | pending |
| 100 sequential marks | membership matches manually recorded expected IDs; all source albums unchanged | pending |
| Rapid keys / swipe / change | no stale item marked, no double mark; repeat suppressed | pending |
| Cancel/change/error | no optimistic success; retain item on failure | pending |
| Favorite | protected unless explicitly disabled | pending |
| Undo | removes only last marked asset from bound album | pending |
| Similar album names | explicit binding and stable ID; no other album writes | pending |
| Album removed elsewhere | block mark, prompt rebind | pending |
| iCloud | dedicated album syncs, same photos remain in originals; no unsupported source writes | pending |
| Videos | autoplay audible, loop, old audio stops on switch/background; cloud-only fails safely | pending |
| iOS swipe and video controls | up mark, left next, right previous, down undo, no swipe when zoomed | pending |
| Real 100k library | profile initial UI, 1000 transitions, 1000 marks; record P50/P95 switch + write latency, memory, frame drops | pending |

Use Instruments Allocations, Time Profiler and Core Animation; compare local cache vs cloud-only. Record hardware, OS, library size, cache conditions, P95 latency and peak memory. Targets: cached display P95 ≤100ms, no unbounded growth, UI 60fps where feasible. Write latency separately measured, no guarantee until measured. Never attempt to bypass Apple permission prompts. Do not mark tests passed without evidence.
