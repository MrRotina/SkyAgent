# SkyAgent

A native, vendor-neutral macOS real-time desktop AI Agent foundation. Current milestone M0: local screen capture and preview, no cloud inference or action control yet.

## Build and test

Apple Silicon, macOS 13 or later. On the current Mac the Xcode 14.2 toolchain (Swift 5.7.2, SDK 13.1) compiles the M0 code. The project also includes a SwiftPM 5.9 manifest and a compatibility 5.7 manifest. The newer CLT 6.0.3 on this Mac has a duplicate SwiftBridging module map and SwiftPM's nested manifest sandbox cannot run in the managed environment. The scripts use Xcode's direct compiler without changing the machine's global configuration.

```sh
./Scripts/test-core.sh
./Scripts/build-app.sh
```

Open `build/SkyAgent.app` and click Start only when ready to grant screen capture permission. Use Stop to end capture. No Accessibility permission needed for M0. If the system initially denies access, enable SkyAgent under System Settings → Privacy & Security → Screen & System Audio Recording and relaunch the app.

See Docs/TEST_PLAN.md and PROGRESS.md for verified and pending items. The original product spec remains authoritative. No API keys, model calls, network transmission, or recording in M0.
