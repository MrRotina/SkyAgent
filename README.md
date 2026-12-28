# SkyAgent

A native, vendor-neutral macOS real-time desktop AI Agent foundation. M3 includes an offline provider simulation. The macOS app retains optional on-device visual perception. The app has no model connection or action control. A separate local CLI can submit one synthetic image to Ollama.

## Build and test

Apple Silicon, macOS 13 or later. On the current Mac the Xcode 14.2 toolchain (Swift 5.7.2, SDK 13.1) compiles the M0 code. The project also includes a SwiftPM 5.9 manifest and a compatibility 5.7 manifest. The newer CLT 6.0.3 on this Mac has a duplicate SwiftBridging module map and SwiftPM's nested manifest sandbox cannot run in the managed environment. The scripts use Xcode's direct compiler without changing the machine's global configuration.

```sh
./Scripts/test-core.sh
./Scripts/build-app.sh
```

Open `build/SkyAgent.app`. With existing Screen Recording permission, click 刷新来源, choose a display or window, set 5/10/15/30 FPS and a maximum width, then click 开始采集. Stop before changing settings. Selecting another source clears the preview and stops capture. Start again explicitly. If access is unavailable, the app only reports it. Review Screen Recording in System Settings and relaunch if appropriate. No Accessibility access is needed.

See Docs/TEST_PLAN.md and PROGRESS.md for verified and pending items. The original product spec remains authoritative. No API keys, model calls, network transmission, or recording in M2.

Width is capped at source size (display pixels or window points), preserving aspect ratio at start. 30 FPS is a target. A minimized or off-space window may be treated as unavailable. Refresh and reselect after loss. See Docs/M1_VERIFICATION.md for measured results and limitations.

## Local perception
Before starting, choose 本地 OCR (off by default or 1/2/5/10 Hz) and 感知遮罩 (lower half by default or upper half). Only the unmasked half is analyzed. Preview still shows the original image. The UI shows rates, last analysis latency, text-region and changed-tile counts, replacements and failures. No recognized strings are displayed or saved. Heuristics can miss sensitive data. Use synthetic content for testing. See Docs/M2_VERIFICATION.md for permission limitations.

## Local image check

Run `./Scripts/run-local.sh test` without a server. The default CLI makes no requests. With a trusted offline Ollama service, use `./Scripts/run-local.sh --check qwen3.8:27b` for a metadata and memory check only. See [local verification](Docs/M3_LOCAL.md) before attempting inference. Real image inference is pending sufficient memory.

## Offline provider demo

Run these commands from the repository root on the target Mac. They use the existing toolchain and a separate CLI. The GUI need not run.

```sh
./Scripts/run-mock.sh
./Scripts/run-mock.sh test
```

The demo submits three built-in fixtures and reports a budget stop on the fourth request. Units are simulated attempts. It accepts no custom payload, model endpoint or credentials. It does not consume capture or OCR output. See [M3 verification](Docs/M3_VERIFICATION.md).
