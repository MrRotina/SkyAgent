# M5 offline session checkpoint

The initial independent prototype started from the merged desktop board tree. PR #11 hardware routing remains pending. The CLI has no capture, microphone, speech, network, model, action or disk storage connection. The executable only uses synthetic typed goals and receipts.

Run `./Scripts/run-session.sh demo` for a three-step local example and `./Scripts/run-session.sh test` for deterministic fault injection. The direct entry point on the target Mac completed sample, classify and summarize, then cleared the receipt history. Tests passed for one worker, invalid result, wrong ticket, unverified receipt, provider disconnect, explicit reconnect and resume, replacing a goal, emergency stop, cancellation-resistant late completion and a bounded 21-step run.

At most one evaluation may be outstanding. Interruption invalidates its ticket synchronously. New work is refused until that worker returns, even if the provider ignores cancellation. No automatic reconnect or replay occurs. An unresponsive provider can therefore keep the slot occupied. Pause retains verified steps. Replacement drops old evidence. Stop is latched until explicit clear. Clear drops session references but cannot erase copies retained by a provider.

The maximum synchronous invalidation time in one five-case run was 34,750 ns. This is a local measurement only. It excludes worker drainage, user input latency, media, network and remote cancellation. No end-to-end deadline is claimed.

Future work includes a cancellable media transport. Evaluate WebRTC and LiveKit against latency, privacy, reconnect and deployment cost before adding dependencies. Voice remains optional. Simulated commands use fixed tokens. Audio playback cancellation remains open. Microphone, real providers and persisted memory require separate scope decisions.

## Interactive session and deadlines

Run `./Scripts/run-session.sh interactive`. Try `inspect`, `confirm`, `next`, `history`, `disconnect`, `connect`, `next`, `resume`, `clear` and `quit`. Each command is an exact local control. There is no shell execution, model input or transcript storage. Input waits outside the main actor. A targeted run verified one sample receipt, a blocked advance after reconnection, explicit resume, and zero retained steps after clear and exit.

A five-second default deadline applies to each evaluation, configurable in tests from 1 to 60,000 ms. The watchdog invalidates the active turn and cancels the worker. Dispatch and completion independently check monotonic time. A non-cooperative provider may keep the sole slot occupied even after timeout. A timeout requires an explicit new plan. No remote effects or refunds are implied. The 50 ms test injected a late valid receipt after timeout and verified one call, zero committed steps and no resume or automatic retry. A second five-case interruption run observed a maximum of 125,083 ns for synchronous state invalidation. Timing varies with load.

## Desktop acceptance

The release build from Scripts/build-app.sh passed the following checks through 离线任务 on the target Mac. The capture window stayed idle. Each evaluation uses a 1.5 s synthetic delay.

1. Select 检查样本. Advancing was disabled until confirmation. Simulated 暂停 during step one left 0/3 verified. Resume and manually advance to 1/3.
2. Disconnect and reconnect. Progress remained 1/3 and advancement stayed disabled until resume. Two further manual advances completed 3/3 with verified receipts.
3. Simulated 改为比较 discarded history and required fresh confirmation. Simulated 停止 during evaluation latched stop at 0/3. Clear returned to 0/0.
4. Close during evaluation of the 21-step plan. Reopening showed an empty task and disabled advancement.

The direct test suite also passed stale approval, rejected transcript approval, reconnect before confirmation, deadline and fault injection, five cancellation paths and a complete 21-step run. The demo and interactive CLI passed. Xcode 14.2 SwiftPM built SkyAgent and ran SkyAgentSession via the 5.7 manifest. The 5.9 manifest was not exercised. At this initial checkpoint recovery was in memory only. No live speech recognition, external effects or persistent session storage were tested or added.

## Optional desktop recovery

Only 暂停并保存 writes a snapshot. It interrupts pending work and atomically replaces one file under Application Support in SkyAgent/OfflineTasks. Save again for later progress. Closing, stopping, clearing the current task or completing a plan leaves that snapshot unchanged. 删除存档 removes the file independently. No automatic load, approval, replay, synchronization or upload occurs.

Format v1 has five bytes for version, synthetic goal, rounds (1–10), completed prefix length and disconnected flag, followed by a 32-byte SHA-256 checksum for accidental corruption. The checksum provides no authentication or encryption. No identifiers, approvals, receipt bodies, commands, media, credentials or user settings are serialized. Saved progress is labeled separately from new receipts. This format must stay isolated from real actions. The folder requests backup exclusion. Deletion makes no secure erasure guarantee.

Release GUI check at 257c25b passed on the target Mac. Started empty, saved a disconnected 1/3 inspection, quit the app and verified exit. On relaunch the panel opened empty. 恢复存档 showed disconnected 1/3. 模拟重连 required fresh confirmation. Manual steps two and three completed 3/3. Deleted the test snapshot, cleared memory and confirmed no snapshot remained. Capture stayed idle.

Scripts/run-session.sh test passed including replacement, restart, late completion after save, invalid count, truncation, extra bytes, wrong version, checksum mismatch, missing file, repeated erase and refusal of a directory at the file path. No power-loss or disk-full injection was performed.

## Text plans and one memory-board action

Use 生成计划 with 检查 or inspect, 比较 or compare and an optional round count from 1 to 10. 标记中心 or mark takes no arguments. The grammar accepts at most 64 UTF-8 bytes. No free-form command execution, native event, cloud request or audio input is involved. The session can only propose a fixed point at (160, 80) on a 320 by 160 MockExecutor board. A valid current receipt, approved plan, M4 validator and checked board mutation are required. Mark plans cannot be saved or restored.

Release acceptance at 9baa60d rejected mark 2 at 0/0. 标记中心 showed three steps, required confirmation and disabled saving. After sampling, the 10-second observation expired. Advancing failed at 1/3 with further execution disabled. 重新审核 kept the prefix, required confirmation and refreshed the proposal. Manual advancement verified the center mark and completed 3/3. The main window stayed idle. The six offline test groups and direct release and SwiftPM builds passed. Audio work is deferred.

## Synthetic result feedback

The task panel and CLI history show deterministic integer samples and typed results. For zero-based round r the pair is A = 40 + 3r and B = 45 + r. Inspection checks A ≥ 50. Comparison computes B minus A. Each receipt must match the current turn and expected result. This checks a local fixture contract only. No real perception or model reasoning is involved. Restored steps have no stored receipts and are excluded from totals. No result fields were added to the snapshot.

At 46fe3e4 the release panel completed 比较 2 in five steps. The pairs (40, 45) and (43, 46) produced 5 and 3. The summary showed two rounds, minimum 3 and maximum 5. Clearing returned to 0/0 and removed all results. Capture stayed idle. Seven test groups passed, including negative differences, threshold counts, wrong payload rejection and recovery boundaries.

## Routed plan acceptance

At 8e9f6af the release panel showed a synthetic change for the 21-step comparison. Replacing it with 标记中心 showed a described observation and a fresh three-step review with advancement disabled. After explicit confirmation and manual stepping, the panel showed (40, 45), one verified center mark, 3/3 complete and disabled advancement. Closing returned to idle capture. The CLI also reported review for compare 2 before confirmation.

Eight session groups and five M3 mock groups passed. A malformed planning reply consumed exactly one attempt and produced no steps. Explicit review succeeded on the second attempt. Tests also rejected stale tickets, duplicate or injected marks, and early approval, and covered replacement, disconnect and stop. One run measured 51,292 ns maximum synchronous turn invalidation across five interruptions. This excludes user input, scheduling, worker exit and remote latency.

The original M5 scope includes a real-time provider and WebRTC/LiveKit evaluation and integration. These remain open. Reconnect and interruption evidence is local simulation only. No real network-loss test, end-to-end interruption bound, live board perception or real model planning has been established. Future synthetic integration should keep the action target in memory and separately validate an allowlisted plan before confirmation. Audio remains deferred.

## Connection generation and explicit recovery

Reconnect now replaces prior resume-only behavior. A new connection invalidates approval. Review and confirm again, then manually advance. No step is replayed. The session channel rejects wrong-generation envelopes, stale dispatch and delayed receipts. The production transport remains in memory.

Scripts/run-session.sh loopback uses IPv4 localhost only. After a FIN with one outstanding read, a new TCP pair was connected. Resume and the old approval failed. Fresh confirmation and one manual advance accepted a one-byte test acknowledgment on the new pair. Nine session test groups also passed. A local run measured 2.058 ms from initiating FIN to observing disconnection and 1.191 ms from stopping to observing worker release, including polling. This exercises test-only sockets, without a remote protocol, authentication or a GUI latency claim.

## Dedicated observation bridge — local capture verified

Only the app-launched synthetic child, its bound window and an active capture epoch can supply changes. Select 960 px, 2 Hz local OCR and 上半屏 before 专用合成采集. This leaves the moving lower strip visible to the change detector. Once changes appear, open 离线任务 and choose 窗口标记. The mock receives only the number of changed tiles. No OCR text or frame crosses into the task. The initial observation must have a positive count and be at most two seconds old. Before dispatch and receipt acceptance, the epoch must still match, the latest observation must be fresh and the initial sample must be within 30 seconds. Confirmation gates three manual steps. The only effect is a memory-board mark. A paused or disconnected pending mark requires new review.

Scripts/run-session.sh observation generated two 640 by 360 images in memory and ran Vision, change detection, mock planning, approval and one verified memory mark. The local sample had 3 changed tiles, 58 ms from image timestamp to plan and 1.433 ms from reading to review. This excludes ScreenCaptureKit. Ten session groups passed including six invalidations before delayed mark completion. In an offline release task, stop to SwiftUI state observation took 9.85 ms and step release took 27.80 ms. These single samples exclude display scanout and remote latency.

Optional cloud check after separate credential readiness. Use only the dedicated synthetic window with its original-frame preview. After a successful single Flash color match close the preview and open a fresh task panel. Choose 采用已验证云结果 within 120 seconds of the original frame. This consumes the match for one local plan and never sends a request itself. The same source and a fresh local change are required. Explicitly review, confirm and step. Model text has no execution path. Bridge tests with injected replies accepted the correct color order and rejected a mismatch.

Release 6265442 passed on the dedicated dynamic window after screen recording preflight succeeded. Capture was set to 15 FPS at 960 by 540 with 2 Hz local perception and upper-half masking. Three changed tiles produced a plan in 687 ms from the observation frame timestamp. Review prevented advancement until confirmation. All three manual steps completed with one verified memory mark at (160, 80). A second plan showed 372 ms. Stopping during its first step left 0/3, with 10.00 ms until the SwiftUI phase callback and 34.70 ms until the step worker returned. These local measurements include sample age and scheduling and are not a display or remote latency guarantee. Capture stopped at 880 received frames, 20 mailbox overwrites and zero conversion failures. The selected source and preview cleared, FPS returned to zero and stop was disabled.

### Operator acceptance of the optional cloud gate

In the release GUI the operator verified the dedicated 960 × 540 synthetic window with blue on the left, red on the right, a fictional label and a moving orange strip. One full-frame request at 18:43:08 (freeze time) returned the expected colors in 968 ms. The UI reported 383 input and 9 output tokens (392 total), estimated USD 0.0001257 at peak rates. This is an estimate. The credential field disappeared and the allowance reached 0/1.

After returning at 18:43:48, adopting this match disabled reuse. A fresh three-tile local observation took 396 ms from frame to plan. The two measurements refer to different frames and exclude the intervening operator delay. The local mock plan required confirmation before advancement and completed 3/3 with one memory mark at (160, 80). Closing and stopping cleared the preview and source with zero FPS, 1,122 received, 23 overwrites and no conversion failures. The synthetic helper was absent at follow-up.

Injected transport checks also rejected incorrect colors, expired and future matches, repeat attempts and revoked grants. The only cloud contribution was a single image classification. Planning remained local with no continuous model stream or system control.

### TCP receipt boundary

Run `Scripts/run-session.sh loopback` on macOS. Only this test injects a TCP transport. A loopback peer echoes a length-prefixed ASCII version, generation UUID, turn UUID, goal, ordinal, step and optional tile count. Each side caps the body at 128 bytes. Only an exact echo produces the local synthetic receipt. This measures correlation, not authentication or verification of remote work.

In one local run, peer FIN to disconnected and drained took 2.320 ms. Stop to drained took 1.344 ms. A new connection rotated both IDs, required new confirmation and accepted a split reply only after completion. At the mark step, wrong generation, wrong turn, 129-byte declared size, truncated body and a previous sample reply all halted progress at 1/3. No automatic retry. All ten default session groups passed with `Scripts/run-session.sh test`. No public listener, remote model, media or OS input was exercised.

### Independent process cancellation

Run `Scripts/run-session.sh peer` on macOS. The test starts a separate copy of the executable over an inherited Unix stream socket pair. This needs no network listener, credentials, media or model. The release app still uses the in-memory transport. A single outstanding step uses the versioned 128-byte limit above with OK, BUSY, STOP and STOPPED envelopes. The child checks the generation, unique turn IDs and the expected synthetic sequence. An exact STOP cancels the pending synthetic sleep. The child awaits cancellation before issuing STOPPED. The parent refuses late OK during cleanup and accepts only an exact STOPPED for that request. Cleanup has a 250 ms budget plus scheduling. A failed or missing receipt leaves peer cancellation unconfirmed.

In each run the first peer exited mid-step. Reconnection required fresh review with a new generation. Two steps completed on the replacement connection. Stop during the third step immediately latched stopped, and the delayed result never advanced past 2/4. Four total requests included the interrupted attempt. No replay occurred.

| Injected behavior | Confirmed | Stop to observed local drain, one sample |
| --- | --- | --- |
| Correct cancellation receipt | Yes | 3.959 ms |
| Wrong generation on receipt | No | 4.700 ms |
| Silent after late result | No | 251.813 ms |

These intervals include local polling and scheduling. The child process exited successfully in every case. This exercises cooperative cancellation in a separate local process only. Network loss across hosts, a real provider's cancellation semantics, media transport and cloud latency remain unverified.

### Persistent session fault regression

Run `Scripts/run-session.sh peer` for nine cases. Each uses a real local child process over an inherited Unix stream socket. The harness injects delays, application message loss and stale envelopes without changing network settings. The first connection ends mid-request. After reconnection, old approval fails and two newly reviewed steps succeed. Each case issues exactly four requests including the interrupted one. The table reports single observations including polling and scheduling.

| Third step injection | Observed state | Dispatch to local drain |
| --- | --- | --- |
| 150 ms synthetic delay | Ready at 3/4 | 156.085 ms |
| Result held until the 350 ms deadline triggers STOP | Timed out at 2/4, late result discarded | 356.197 ms |
| Complete result omitted | Timed out at 2/4, STOP acknowledged | 356.017 ms |
| Child exits during step | Disconnected at 2/4 | 3.181 ms |
| Actual prior generation with current turn ID | Failed at 2/4 | 4.705 ms |

The other four cases latched stopped immediately at 2/4. Stop to observed drain took 4.664 ms for an exact confirmation, 4.647 ms for a rejected generation, 252.761 ms for silence and 252.041 ms for an exact receipt deliberately held for 400 ms. Only the first counted as confirmed. After the child exited the harness read the delayed receipt separately and checked it against the full expected envelope. No late result or confirmation reopened the session.

Separately, `Scripts/run-session.sh loopback` exercised IPv4 localhost TCP. Peer FIN to disconnected and drained took 2.443 ms and stop to drain took 1.312 ms. Reconnect and split receipt succeeded after new review. All five invalid mark receipts were refused. No IP packet loss was imposed. These tests give no cross-device latency, media or cloud cancellation guarantee.

### Bounded observation delivery

Run `Scripts/run-session.sh flow` and `Scripts/run-session.sh peer`. ObservationFlow binds one fixture epoch to a fresh generation and permits one in-flight sample plus one waiting sample. Replacement affects only the waiting observation. Ordered task approvals and stop messages remain separate. Dispatch and completion both recheck the two-second source age. An in-flight reply can complete while a newer observation waits if it is still fresh. Stop clears both slots synchronously and permanently rejects new offers. A replacement flow needs a fresh binding. The transport owner must stop the flow when the source changes and match the full reply envelope before completion.

A synthetic producer varied the changed-tile count every 2 ms of requested sleep. A separate local process delayed each response by 30 ms. One run delivered 12 of 120 observations including number 120, with 108 replacements, zero expiry and no backlog after drain. Counts vary with scheduling. An injected clock separately verified future and expired offers, queue and response expiry, duplicate rejection and source and generation isolation.

For interruption the peer held observation 121 while the producer offered 20 more. Only 141 remained queued. Local invalidation took 1.5 microseconds. A late result was discarded and the matching fixture STOPPED arrived 5.305 ms after stop. Counts remained frozen. These are single local timings, excluding UI rendering. STOPPED here confirms the synthetic peer ended its wait. It cannot establish remote compute cancellation or retract data already sent. All nine independent peer regressions passed after sharing the test socket code.

Only aggregate counts, sequence and fixture identities cross the inherited socket. No image, OCR, media service, endpoint or system action is involved. The cross-process transport is confined to tests. The local task integration below retains manual approval.

### macOS task integration

The existing task sheet polls only the already selected synthetic observation feed every 200 ms while reviewing, ready or pending. No capture or network request is started by polling. The displayed tile count and the mock plan stay bound to the reviewed observation. A current sample can support multiple manual steps within its two-second lifetime. Each dispatch also pins that sample until completion. A later sample cannot prolong it. The plan remains limited to 30 seconds. The sheet rejects source loss, time reversal and inconsistent same-time samples. Invalidating a task stops its observation flow and clears both slots. Closing cancels the polling task.

`Scripts/run-session.sh test` verified 100 coalesced updates without auto-approval, time reversal during a pending mark, late result rejection, loss during review and stop. A second case reused a frame for the mark and held its response for 2.05 seconds. A new observation could not rescue the expired step. Existing interruption and review checks passed.

`Scripts/run-session.sh observation` passed with generated pixels, Vision, three changed tiles, a local mock plan, explicit confirmation and one memory-board mark. The frame-to-plan display read 46 ms in one run. The session module compiled and the app entry type-checked. This batch did not launch the release GUI or capture a screen. Poll cadence and visual behavior in the running sheet remain unverified.
