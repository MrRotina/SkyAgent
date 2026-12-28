# M0 verification plan

Automated: `./Scripts/test-core.sh` (five core checks including bounded latest frame behavior, concurrent publication, configuration and initial metrics), `./Scripts/build-app.sh` (three module direct compiler build and local app bundle signature verification). Equivalent XCTest wrapper is retained for SwiftPM in a working environment.

Manual on the target Mac (after explicit screen recording consent):
1. Open build/SkyAgent.app; verify idle state and no frame count.
2. Click Start, grant only Screen Recording permission if prompted. If needed, relaunch and repeat. Do not grant Accessibility.
3. Check preview reflects screen changes, FPS, size, frame count and timestamp. Capture excludes SkyAgent where discoverable.
4. Observe CPU and RSS at baseline, start and during a 10-minute test. Record FPS and dropped frames. ScreenCaptureKit may emit no complete frames on an unchanged screen, so use a synthetic moving window for a controlled rate test.
5. Stop, record count and memory again; wait at least 30 seconds. No new frames and preview is cleared.
6. Repeat start/stop five times. Error handling was verified when screen permission was not granted.
7. Network monitoring: verify lack of screen upload by code review and process socket snapshots; do not claim continuous packet audit unless actually performed.

Record actual evidence, known limits, and test conditions. Do not claim M0 acceptance if live capture or 10-minute test remains unverified.
