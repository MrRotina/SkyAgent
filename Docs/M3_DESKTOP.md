# M3 desktop model verification

## Completed offline

Release build and strict signature verification passed. The shared command entry point exited disabled. Three adapter regression groups passed. Three in-process desktop groups instantiated the SwiftUI panel and checked its fitting size, default-off state, offline simulation, credential clearing, opt-in, duplicate submission, budget rejection, redacted failures, incorrect colors, usage, timeout, cancellation and revocation. Injected responses used synthetic values. The 268-token CLI result is not evidence of a live GUI request.

## Operator acceptance passed

Release 5f8b427 opened idle without source refresh or capture. The operator confirmed initial cloud-off and disabled submit, successful offline simulation, masked input and empty-field refusal after clearing. With one authorized synthetic request the panel reported left red and right blue, 944 ms, 259 input and 12 output tokens (271 total). Displayed peak estimate USD 0.0000553, not a bill. After submission and again after reopening the panel, the grant was off, the field absent, remaining attempts 0/1 and submission disabled. The app remained idle.

## Procedure

1. Use the newly built `build/SkyAgent.app` after closing any older instance normally when safe. Keep capture idle. No permission or source refresh is needed.
2. Open 模型测试. Confirm the switch is off. Use 离线模拟 and confirm the offline success label. Enable the switch and verify empty input disables submission. Verify 清除 removes temporary input.
3. For an authorized synthetic trial enter the credential directly in the secure field. Click 发送合成图（计费） once. Only the generated 128 × 64 PNG and fixed prompt go to DeepSeek. Never put a credential in chat, command arguments, files or reports.
4. Expect a correct left-red/right-blue result, one attempt, elapsed time, token counts and peak-rate estimate. Record only those aggregates. Close and reopen the panel to confirm no retained credential, cloud off and the attempt still consumed. No retry on failure.

One cloud reservation per window lifetime, 25-second router deadline, 48 output tokens and USD 0.0004 estimated budget. The estimate is not a billing cap. See M3_FLASH.md. Timeout and cancellation may still incur charges. Actual billed charges were not verified. The release build is ad hoc signed as before. Capture permissions were not changed or exercised.
