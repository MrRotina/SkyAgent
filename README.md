# SkyAgent

A native, vendor-neutral macOS real-time desktop AI Agent foundation. M3 includes an offline provider simulation. The macOS app retains optional on-device visual perception. The desktop panel and DeepSeek CLI can send a built-in synthetic image with explicit opt-in. The desktop panel can also freeze an explicitly selected window for local analysis. Sending its full unmasked PNG to DeepSeek requires a separate per-frame confirmation. The desktop 动作试验 window defaults to a simulated center click on its own blank board. Explicit confirmation permits one in-window AppKit center click per process. No cross-app input is available. A separate M4 lab simulates actions in memory.

## Offline task preview

Open **离线任务**, select 检查样本 or 比较样本, wait for the offline model observation, review the steps, then click 确认计划 and 执行下一步. Each step uses a synthetic receipt. Try 比较 2 for two numeric differences and a final range. Only results from the current session count. Type 检查 2, 比较 3 or 标记中心 and click 生成计划. The center mark uses only a memory board. Quick controls pause, replace or stop tasks. Reconnect requires fresh plan confirmation before manual advancement. Closing clears memory. 暂停并保存 explicitly replaces one local snapshot. 恢复存档 loads it into an empty session for review. 删除存档 removes it. The panel has no audio, network, capture or system input connection. See [offline session checks](Docs/M5_OFFLINE.md).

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
Before starting, choose 本地 OCR (off by default or 1/2/5/10 Hz) and 感知遮罩 (lower half by default or upper half). Only the unmasked half is analyzed. Preview still shows the original image. The UI shows rates, last analysis latency, text-region and changed-tile counts, replacements and failures. The continuous M2 panel displays counts only. The separate manual window panel shows local OCR in memory. Heuristics can miss sensitive data. Use synthetic content for testing. See Docs/M2_VERIFICATION.md for permission limitations.

## Action lab (M4 simulation)

Run `./Scripts/run-actions.sh test` for checks and `./Scripts/run-actions.sh` to build. Open `build/SkyAgentActionLab.app`. Select a plan, review it, then execute the simulation. Esc stops it while the lab is active. The lab has no connection to capture, model output or OS events. See [lab verification](Docs/M4_LAB.md).

## Manual window analysis

Select a window and start capture, then choose 选帧预览. The frozen image and local text remain on device by default. This path uses the entire frame at capture resolution, including visible sensitive information. M2 masks do not apply. Review the source and preview before granting any upload. Full displays are excluded. See [scope and acceptance](Docs/M3_WINDOW.md).

## Desktop model panel

Build with `./Scripts/build-app.sh release`. Open the new app and choose 模型测试 → 离线模拟 to check the local path. No screen permission or credential is required. Cloud defaults off. For the paid synthetic path and verified operator results see [Desktop verification](Docs/M3_DESKTOP.md).

## DeepSeek Flash CLI

Run `./Scripts/run-flash.sh` to build in disabled mode and `./Scripts/run-flash.sh test` for offline tests. No credentials are required for either. See [Flash verification and limits](Docs/M3_FLASH.md) before any paid trial. The CLI passed one live synthetic image trial.

## Offline provider demo

Run these commands from the repository root on the target Mac. They use the existing toolchain and a separate CLI. The GUI need not run.

```sh
./Scripts/run-mock.sh
./Scripts/run-mock.sh test
```

The demo submits three built-in fixtures and reports a budget stop on the fourth request. Units are simulated attempts. It accepts no custom payload, model endpoint or credentials. It does not consume capture or OCR output. See [M3 verification](Docs/M3_VERIFICATION.md).

For the local capture integration use only 专用合成采集 with local OCR at 2 Hz and 上半屏 masking. Once changes appear, choose 离线任务 → 窗口标记. Only an aggregate change count goes into mock planning. Review and step manually. Close the panel and stop capture separately. See [acceptance and limitations](Docs/M5_OFFLINE.md).

For an offline two-image Flash rehearsal use `Scripts/run-flash.sh pair-cli --offline`. See [pair checks and operator safeguards](Docs/FLASH_PAIR.md). Two independent live HTTP requests passed with generated images. Continuous GUI capture remains unverified.

For an offline, reviewed visual plan try `visual blue 3 B` in `Scripts/run-session.sh interactive`. Only a synthetic memory board is used. See [commands and safety checks](Docs/M4_LAB.md).

The [visual proposal CLI](Docs/VISUAL_CLI.md) supports an offline rehearsal and a separately enabled, one-request synthetic vision test. It defaults to suggestion-only review, with no system input.
