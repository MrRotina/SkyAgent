# M0 verification record — 2026-12-28

Environment: MacBook Pro (M1 Pro, 32 GB), macOS 26.0.1; direct Xcode 14.2 compiler (Swift 5.7.2/SDK 13.1), Apple Silicon build. No dependency install, toolchain security change, or cloud request.

## Build, automated checks, and permission gate
- Native arm64 app built and ad hoc signature verified.
- Command-line checks: 5/5 (configuration, bounded latest frame, reset, initial metrics, concurrent publication); actual capture uses tested mailbox.
- Opened actual app and observed idle FPS/count 0, Stop disabled.
- Before permission grant, Start was correctly refused with an explicit system permission error.
- User granted Screen Recording and started capture; observed running state, live advancing frame time and count. No Accessibility grant needed.

## Live samples (Activity Monitor, process only)
Timestamps from SkyAgent's last frame; metrics are point samples, not mean/p95. Activity Monitor "Memory" value is not equivalent to RSS. CPU is per-process % CPU, not percent of all cores. VM was running at first sample.

| Local last frame | FPS | Received | App-level drops | Activity Monitor memory | CPU | Network tx/rx |
|---|---:|---:|---:|---:|---:|---|
| 15:44:07 | 15 | 740 | 2 | ~42.2 MB (nearby sample) | 39.4% (nearby sample) | 0 B / 0 B |
| 15:45:01 | 14 | 1500 | 2 | ~44.9 MB (nearby sample) | — | — |
| 15:46:51 | 14 | 3081 | 3 | 50.2 MB | — | — |
| 15:47:50 | 14 | 3918 | 3 | 46.2 MB | — | — |
| 15:48:18 | 14 | 4312 | 5 | — | 41.5% | — |
| 15:48:58 | 14 | 4873 | 5 | — | 41.6% | — |
| 15:49:44 | 15 | 5534 | 7 | 50.4 MB | — | — |
| 15:50:25 | 15 | 6118 | 7 | 46.3 MB | — | — |
| 15:51:03 | 14 | 6678 | 7 | — | — | 0 B / 0 B |
| 15:51:30 | 14 | 7069 | 7 | 50.3 MB | — | — |
| 15:52:00 | 14 | 7499 | 7 | — | 43.0% | — |
| 15:52:28 | 15 | 7905 | 8 | 50.4 MB (nearby sample) | 43.4% | — |
| 15:53:26 | 13 | 8724 | 8 | — | — | 0 B / 0 B |
| 15:54:10 | 14 | 9343 | 9 | 50.4 MB (nearby sample) | — | — |

Default capture dimensions: 1280 × 827 on this host. Reported drops are mailbox overwrites plus image conversions that failed, not SCK's full upstream loss count.

Observed live capture window 15:44:07 to 15:54:10 (10 min 3 sec), with continuously advancing frame timestamps/counts on all sampled points. Stop immediately afterwards: FPS 0, 9397 total received, 9 dropped, no preview frame. Activity Monitor Memory 25.5 MB and CPU 0.1% after stop. The long-run samples fluctuated 42.2–50.4 MB with no sustained increase across the later samples. This is not a heap/leak-profiler proof. Process network counters read zero at all sampled points; not a packet-level network audit. After 30+ seconds stopped, UI still displayed FPS 0, 9397 frames and 9 drops, no preview; Activity Monitor CPU 0.0%. Five additional short capture cycles received nonzero frames and returned to idle with zero FPS and no preview. Recorded stop frame counts were 16, 11, 12, 13, 9. A sixth short start followed by closing the active window caused original PID 13344 to exit; reopened app used new PID 14941 and initial UI showed 0 frames and FPS 0. App left idle. No Accessibility permission, cloud or actual game interaction was used. Process-level shell sampling unavailable (`pgrep`: sysmond service not found); Activity Monitor used as observed fallback.

## Acceptance and limitations

- **Pass:** direct Xcode compiler arm64 build, signature verification, five automated core checks, initial idle state, denied permission, user-approved live capture, 10+ minutes of sampled observation, frame counts frozen after stop, five repeat cycles, exit/reopen.
- **Observed:** 13–15 FPS point samples after initial startup; 1280×827; 9/9397 app-level drops (~0.096%); CPU 39.4–43.4% sampled, memory 42.2–50.4 MB during long run, 25.5 MB after stop. Zero process network bytes sampled. Windows VM was running.
- **Not verified:** IDE/SwiftPM build in this managed environment, packet-level audit, detailed memory leak profiling, controlled synthetic movement benchmark, display/window switching, 30 FPS operation, model throughput, or game impact/FPS. Activity Monitor observations are not p50/p95 or system-wide load.
- **Review note:** stopCapture/removeStreamOutput errors are currently ignored after the output closes and queue drains. Surface cleanup errors in M1 and add fault-injection tests. No evidence of failed cleanup in this run.
- No code was changed during the long-run or repeated-cycle test.
