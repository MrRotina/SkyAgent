# M1 verification on the target Apple Silicon Mac

Release builds using Xcode 14.2, Swift 5.7.2 and SDK 13.1. Direct core runner passed 9/9. The instrumented SwiftUI app exercised the production view model, preview timer and ScreenCaptureKit with two dedicated child processes and existing permission. No user desktop was selected.

| Target | Approx seconds | Received | Actual FPS | Overwrites | Conversion errors | P50 / P95 ms | CPU % |
|---|---:|---:|---:|---:|---:|---:|---:|
| 15 | 30.7 | 455 | 14.80 | 0 | 0 | 16.7 / 31.9 | 29.6 |
| 30 | 614.3 | 17950 | 29.22 | 187 | 0 | 18.6 / 34.1 | 52.4 |

Both inputs used a moving bar at 960 × 540, width cap 1280. Last periodic sample before stop. FPS is approximate as timing starts at first preview and UI counters refresh every 250 ms. CPU is cumulative app process time divided by elapsed interval, single-core scale, excluding generators. Peak RSS was 131.0 MiB at both endpoints (process high-water mark including startup and lifecycle checks). P50/P95 are final rolling samples, not whole-run percentiles. The 1.04% mailbox overwrite ratio at 30 FPS excludes upstream loss.

- Passed switching between synthetic windows at 5 and 10 FPS settings, disappearance with cleared preview and error, restart on remaining source, five additional start/stop cycles and 30 seconds frozen after final stop.
- Separate 640 px run passed both injected cleanup errors, cleared preview and retry availability. Faults injected immediately after successful system operations to avoid leaving live resources.
- Privacy review: local filter only, audio disabled, no app network, frame file output or input injection. Test logs contain counters only. No packet audit or heap profiling.
- Pending manual checks: display exclusion on an authorized nonprivate desktop, fresh permission denial, multi-monitor/Space behavior and actual OS cleanup failures. No claim of sustained exact 30 FPS or display presentation latency.

## Targeted RSS and socket follow-up
The original 63 periodic readings were high-water marks only. A single RSS_ONLY=1 benchmark run sampled the app process every ~15 s via ps RSS (KiB) and lsof -nP -a -p PID -i. At 30 target FPS over 610 seconds the view model reported 17,676 frames and 60 overwrites. Across 40 active readings, RSS started at 125.3 MiB, varied between 114.3 and 120.3 MiB after the first two readings, and ended at 118.4 MiB. After stopping, three readings were 110.7, 110.3 and 110.3 MiB. No sustained growth observed. RSS differs from Activity Monitor Memory. Stream depth 3 and single mailbox slot verified by source review, without runtime queue instrumentation. No Internet sockets observed in 43 active and idle snapshots. Short connections or leaks cannot be ruled out.

For manual acceptance exit old instances, launch build/SkyAgent.app and run build/direct/release/SyntheticPattern in a terminal. Refresh and choose only SkyAgent Synthetic. Exercise 5/10/15/30 FPS and 640/960 px, stopping between settings. Confirm preview clears and counts freeze. Interrupt the generator during capture and verify visible failure, then relaunch the generator, refresh and retry.

## Release UI acceptance
The release initially reported permission denial despite an enabled entry. Removing and re-adding the exact release app in System Settings and relaunching restored access. On reconnect an existing display session was stopped before testing. No display data was used as test evidence.

The release picker accepted 5, 10, 15 and 30 FPS settings and 640/960 width caps. Only synthetic windows were started by the tester. A 960 × 540 stream cleared on source loss at 117 frames, with both a missing source and an already-stopped stream cleanup error visible. Refresh and explicit reselection succeeded at 640 × 360. Stop returned to idle at 96 frames with zero FPS and no preview. Both generators exited. Multi-display exclusion and cross-Space behavior remain unverified.
