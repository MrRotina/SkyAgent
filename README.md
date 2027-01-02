# SkyAgent

A native, vendor-neutral macOS real-time desktop AI Agent foundation. M3 includes an offline provider simulation. The macOS app retains optional on-device visual perception. The desktop panel and DeepSeek CLI can send a built-in synthetic image with explicit opt-in. The desktop panel can also freeze an explicitly selected window for local analysis. Sending its full unmasked PNG to DeepSeek requires a separate per-frame confirmation. The desktop 动作试验 window defaults to a simulated center click on its own blank board. Explicit confirmation permits one in-window AppKit center click per process. No cross-app input is available. A separate M4 lab simulates actions in memory.

The Home “最近草稿” menu keeps up to five submitted user instructions in memory
for this run only. It restores text to an empty composer without resuming any
plan, capture, provider or authorization. Re-submit against a fresh selected
source and review again. Clear the list from the same menu. See
[Home draft recovery](Docs/HOME_DRAFTS.md) for retention and verification limits.

## Offline task preview

Type 检查 2, 比较 3 or 标记中心 on the home screen and choose **生成计划**. Review the proposed steps, click 确认计划, then 执行下一步. The task uses synthetic samples and a memory board. Pause, resume and stop controls stay in the task sheet. Closing clears the in-memory task. Open **任务与存档** for manual save, restore or deletion. A restored task requires fresh approval.

**开发者模式** starts off. Enable it for sample shortcuts, simulated disconnects, action and model tests, synthetic capture, capture settings and diagnostics. Hiding these controls does not disable active OCR. Source selection, capture state, stop and the OCR warning remain on the home screen. Selected-window frame review remains separate from task submission and still requires explicit authorization before cloud sending. See [offline session checks](Docs/M5_OFFLINE.md).

## Build and test

Apple Silicon, macOS 13 or later. On the current Mac the Xcode 14.2 toolchain (Swift 5.7.2, SDK 13.1) compiles the M0 code. The project also includes a SwiftPM 5.9 manifest and a compatibility 5.7 manifest. The newer CLT 6.0.3 on this Mac has a duplicate SwiftBridging module map and SwiftPM's nested manifest sandbox cannot run in the managed environment. The scripts use Xcode's direct compiler without changing the machine's global configuration.

```sh
./Scripts/test-core.sh
./Scripts/build-app.sh
```

Open `build/SkyAgent.app`. With existing Screen Recording permission, click 刷新来源, choose a display or window, enable 开发者模式 to set 5/10/15/30 FPS and a maximum width, then click 开始采集. Stop before changing settings. Selecting another source clears the preview and stops capture. Start again explicitly. If access is unavailable, the app only reports it. Review Screen Recording in System Settings and relaunch if appropriate. No Accessibility access is needed.

See Docs/TEST_PLAN.md and PROGRESS.md for verified and pending items. The original product spec remains authoritative. No API keys, model calls, network transmission, or recording in M2.

Width is capped at source size (display pixels or window points), preserving aspect ratio at start. 30 FPS is a target. A minimized or off-space window may be treated as unavailable. Refresh and reselect after loss. See Docs/M1_VERIFICATION.md for measured results and limitations.

## Local perception
Before starting, enable 开发者模式 and choose 本地 OCR (off by default or 1/2/5/10 Hz) and 感知遮罩 (lower half by default or upper half). Only the unmasked half is analyzed. Preview still shows the original image. The UI shows rates, last analysis latency, text-region and changed-tile counts, replacements and failures. The continuous M2 panel displays counts only. The separate manual window panel shows local OCR in memory. Heuristics can miss sensitive data. Use synthetic content for testing. See Docs/M2_VERIFICATION.md for permission limitations.

## Action lab (M4 simulation)

Run `./Scripts/run-actions.sh test` for checks and `./Scripts/run-actions.sh` to build. Open `build/SkyAgentActionLab.app`. Select a plan, review it, then execute the simulation. Esc stops it while the lab is active. The lab has no connection to capture, model output or OS events. See [lab verification](Docs/M4_LAB.md).

## Manual window analysis

Select a window and start capture, then choose 选帧预览. The frozen image and local text remain on device by default. This path uses the entire frame at capture resolution, including visible sensitive information. M2 masks do not apply. Review the source and preview before granting any upload. Full displays are excluded. See [scope and acceptance](Docs/M3_WINDOW.md).

## Desktop model panel

Build with `./Scripts/build-app.sh release`. Open the new app and choose 开发者模式 → 模型测试 → 离线模拟 to check the local path. No screen permission or credential is required. Cloud defaults off. For the paid synthetic path and verified operator results see [Desktop verification](Docs/M3_DESKTOP.md).

## DeepSeek Flash CLI

Run `./Scripts/run-flash.sh` to build in disabled mode and `./Scripts/run-flash.sh test` for offline tests. No credentials are required for either. See [Flash verification and limits](Docs/M3_FLASH.md) before any paid trial. The CLI passed one live synthetic image trial.

## Offline provider demo

Run these commands from the repository root on the target Mac. They use the existing toolchain and a separate CLI. The GUI need not run.

```sh
./Scripts/run-mock.sh
./Scripts/run-mock.sh test
```

The demo submits three built-in fixtures and reports a budget stop on the fourth request. Units are simulated attempts. It accepts no custom payload, model endpoint or credentials. It does not consume capture or OCR output. See [M3 verification](Docs/M3_VERIFICATION.md).

For the local capture integration enable 开发者模式 and use only 专用合成采集 with local OCR at 2 Hz and 上半屏 masking. Once changes appear, choose 任务与存档 → 窗口标记. Only an aggregate change count goes into mock planning. Review and step manually. Close the panel and stop capture separately. See [acceptance and limitations](Docs/M5_OFFLINE.md).

### Draft four-step memory review

In 开发者模式 enable local OCR, start 专用合成采集 and wait for a fresh observation before opening 合成窗口四步模拟. Confirm and execute each step separately. The panel checks the synthetic source generation and observation time. It uses fixed memory-board coordinates and sample text. No pixels or recognized text are passed to the task. Stop the task or capture to revoke pending approval. Close and reopen for a fresh plan. Live GUI acceptance is pending.


For an offline two-image Flash rehearsal use `Scripts/run-flash.sh pair-cli --offline`. See [pair checks and operator safeguards](Docs/FLASH_PAIR.md). Two independent live HTTP requests passed with generated images. Continuous GUI capture remains unverified.

### Draft offline frame review

Enable 开发者模式, choose 960 px, start 专用合成采集 and open 双帧离线审核 once a frame arrives. Use 冻结当前帧 and 确认本帧 within two seconds. After cooldown repeat for the second frame. The panel checks colors locally without credentials. 撤销 or 关闭 ends review only. 停止采集 also stops the source.

For an offline, reviewed visual plan try `visual blue 3 B` in `Scripts/run-session.sh interactive`. Only a synthetic memory board is used. See [commands and safety checks](Docs/M4_LAB.md).

The [visual proposal CLI](Docs/VISUAL_CLI.md) supports an offline rehearsal and a separately enabled, one-request synthetic vision test. It defaults to suggestion-only review, with no system input.

### Home visual review · extended GUI checklist

Use an unlocked Mac and the release build from this branch. The four-step example passed. See Docs/TEST_PLAN.md for the verified subset. No recording, permissions, credentials or live provider are needed.

1. Launch with capture idle. Confirm developer controls are hidden. Click 视觉示例 and check that it fills an empty input without submitting. Click 生成计划.
2. Check the offline 320 × 160 board notice, ten-second lifetime, current step and four proposed actions for `visual blue 3 B`. Expect (239, 79), three lines at that point, B and Shift+Right for 100 ms. This local integer centroid differs from the separate live CLI trial. No step should run on open.
3. Confirm each step individually, waiting at least 0.6 s between clicks. Check each receipt, then 4/4 and release. No real cursor, text input or network request is expected.
4. On a new attempt, pause after step one. Replan and verify a fresh review from step one without automatic execution. Stop and close. Reopen and wait over ten seconds. Verify expiration blocks approval.
5. Try `visual green 3 B` and verify a format error with no action. Try `visual red 1 A` and verify (79, 79). Close without approval.
6. Verify 检查 2 still opens the legacy task path. Toggle 开发者模式 to check the separate diagnostics. Leave capture idle and close the panel.
7. With capture idle, enter `visual click red`. Verify one preview step at (79, 79), no action before confirmation and 1/1 after approval.
8. Enter `visual scroll blue 3`. Verify exactly two steps at (239, 79). Confirm the click, pause and replan. Check that the first approval does not carry over. Approve each fresh step separately and expect 2/2 after scrolling three lines. No typing or chord should appear.

### Dedicated preview to memory board · pending operator check

With no capture, `visual live click red` must refuse to plan. In developer mode start only 专用合成采集 at 640 or 960 width. Enter `visual live scroll blue 3`. Verify the preview side agrees with the blue half, then review each step on the in-memory board. Expect two receipts if the colors stay stable. Repeat without approving and wait for the next color reversal or use 停止采集. The old review must become unusable. A reversal between sampled preview frames may go unseen. Only the red/blue ordering is mapped to synthetic markers. These coordinates cannot target a desktop window.

For live reviews choose 读取新帧并审核 after the sheet opens. This avoids binding during presentation. On lost continuity, discard and explicitly replan. The optional `visual follow click blue` allows one automatic pre-approval position change within the original ten seconds. Verify that a new location needs fresh confirmation. A second change or any change after approval must stop the plan.

### Local visual workbench (preview)

Choose **启动合成工作台** on Home to start the dedicated synthetic window. With screen recording already authorized, enter `点击 搜索 输入 A`, `点击 搜索 输入 B 选中`, `点击 详情 滚动 3` or `点击 筛选`. Choose **生成计划**, then **读取新观察**. Review the target and confirm each simulated step separately. **停止** cancels the plan. **停止采集** also ends capture.

In **视觉示例 → 等待画面变化**, try `当详情在搜索左侧时查看详情，然后当筛选可见时筛选`. Each local condition must hold in two consecutive observations before its goal can enter review. The available labels are 搜索, 筛选 and 详情. Missing or ambiguous labels never satisfy a condition. Watch the label positions first, since each wait is limited to eight seconds and each goal still has a ten-second deadline. Each action needs confirmation.

For a local multi-step goal such as `当搜索可见时搜索 B 并选中`, choose **暂停** after the first verified step. Choose **重新定位并审核** after another observation. A second fresh observation must corroborate the same position and context before a new approval is offered. Stop, uncertain delivery, changed targets or elapsed deadlines prevent resuming a partial goal. This is in-memory simulation only.

Only SEARCH, FILTER and DETAILS in the dedicated fixture are eligible. The local planner uses Vision observations and a bounded command grammar. It permits scroll counts 1–8 and sample text A or B in SEARCH. The optional selection step simulates Shift+Right. All effects stay on a disposable memory board. The default is local-only. Choosing optional DeepSeek review makes a separate per-request consent available for the synthetic layout, without a screenshot. This path never sends system input. If a label disappears, check the interruption message and reposition only when offered. Never repeat a step with an unknown result.

### Local text targets in one selected window

Select a window, switch on **仅本次启用文字定位**, choose the upper or lower half to read and start capture. The other half remains masked for perception. Window tasks use local OCR at 2 Hz. This switch starts off, is consumed at startup and does not follow a source change. The window image send path is unavailable during this mode. The preview still shows the original window. For offline practice use **启动合成工作台** and try `点击「SEARCH」；点击「FILTER」滚动2行`.

Enter complete, case-sensitive OCR labels inside 「」. Examples include `点击「REPORT」；点击「ARCHIVE」滚动2行` and `点击右侧「项目 7」`. Qualifiers 左侧, 右侧, 上方 and 下方 refer to the whole window. Use a full-width semicolon to separate goals. Limits are four targets and eight simulated steps, scroll 1–8 lines, test input A or B, optional 选中. Avoid secrets or sensitive labels. Matching uses one OCR region per label, up to 32 letters, digits, spaces or simple punctuation (-_./). Ambiguity blocks approval.

Review the window number, normalized position and steps. Every confirmation changes only a memory board. The selected app receives no input. Feedback verifies the board receipt and a later observation of the target, not a change in the selected application. Quoted goals cannot use cloud advice or task persistence.

### Ground a request in the currently visible labels

With a local window task active, enter a short instruction using exact visible labels, for example `请先在 REPORT 输入 B 并选中，然后到 ARCHIVE 向下翻三行，最后查看 HOME`. For explicit spatial ordering, try `请从左到右依次点击 REPORT、HOME 和 ARCHIVE`. The workbench also offers **视觉示例 → 按当前画面理解** when the input is empty.

This local interpreter recognizes a bounded Chinese vocabulary, names of at least two characters and one to four visible targets. It has no open-ended language model. Missing, overlapping or unsupported instructions stop before planning. For duplicates specify a side, or use the quoted form for an exact selector. Only anonymous slots, bounded intents and the permitted geometry enter the layout provider. Confirm each simulated action individually. Position changes can invalidate an approval. Previously verified goals are never reordered or replayed.

### Preparing a release without replacing the current app

Run `bash Scripts/build-app.sh release --stage` to build the normal app at
`build/ReleaseCandidate/SkyAgent.app`. This does not launch it or replace
`build/SkyAgent.app`, benchmark hosts or independently signed controllers.
Keep that candidate location fixed for subsequent operator acceptance.

Use `bash Scripts/build-app.sh release --stage-check` to verify that the staged
signature and build inputs still match. Exit 0 means reuse is possible. Exit 3
means a rebuild is needed. Signature verification failures remain errors.
For the normal output location, use `release --check-build`.
Repeated ordinary builds reuse a matching sealed bundle without signing again.
Source or toolchain changes require a new build. Local ad hoc signing remains
in use, so changed code may still need normal macOS permission renewal.
