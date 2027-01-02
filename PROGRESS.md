# SkyAgent — project progress

Updated 2026-12-28, M0 verified on target Mac. The original specification requires staged delivery; do not treat later milestones as implemented.

| Milestone | State | Evidence / remaining scope |
|---|---|---|
| M0 native local preview | Functional acceptance passed | Native arm64 app, 5/5 core tests, live capture 10+ min, 5 restart/stop cycles, exit and idle verified |
| M1 stable frame pipelines and sources | Verified | See Docs/M1_VERIFICATION.md |
| M2 local perception | Verified on synthetic windows | See Docs/M2_VERIFICATION.md |
| M3 model providers | Mock and Flash CLI verified | See Docs/M3_VERIFICATION.md and Docs/M3_FLASH.md. One live synthetic image passed in 778 ms. |
| M4 controlled actions | Simulation and dedicated AppKit board verified | See Docs/M4_LAB.md. No system input delivery. |
| M5 real-time interaction | Single Flash match to reviewed local plan and TCP recovery verified | Live provider, WebRTC/LiveKit integration and end-to-end interruption tests pending. Audio deferred. |
| M6 host window control | macOS host route selected | Synthetic Mac targets only. Native guest integration deferred. See ADR 0001. |

## Team results
- Desktop research/capture Agent: public source review, ScreenCaptureKit capture, production bounded latest-frame mailbox and session isolation.
- Stream research Agent: provider docs and ADR, official protocol links and comparison experiment.
- Environment/UI Agent: compiler smoke tests, native SwiftUI app, state/preview/metrics, independent read-only review.
- Lead: architecture decision, core, packaging and integration, five checks, end-to-end live verification, acceptance record.

## Verified limits
- macOS 26.0.1, M1 Pro 32 GB; Xcode 14.2 Swift 5.7.2 SDK 13.1 direct compiler. CLT 6.0.3 duplicate SwiftBridging module; SwiftPM manifest sandbox blocked. No global toolchain change.
- Verified native app; source build via direct compiler, not an Xcode IDE project build. No distribution signing.
- Live window observed 15:44:07–15:54:10 (10 min 3 sec), final stop 9397 frames / 9 app-level drops; sample 13–15 FPS at 1280×827. Process memory 42.2–50.4 MB sampled; after stop 25.5 MB. CPU 39.4–43.4% sampled (per-core Activity Monitor scale), fell to 0.0–0.1% after stop. Network process counter 0 B/0 B at sampled points.
- Permission was explicitly approved and granted by user; app left idle, starts only on user action. No screen frames stored, no cloud or input control.
- Full packet audit/leak profiler/source picker/30 FPS and model inference benchmarks still unverified. See Docs/M0_VERIFICATION.md.
- Next recommended M1; then M2/M3 gated provider comparison with synthetic content and user-approved budget.

## M1 implementation
- Started on independent branch. Core rolling latency and separate drop counters added. Integration and acceptance pending.
- Integration: 9 core checks passed, release app built and signature verified. Synthetic switching, disappearance and five restarts passed. Long run underway.
- Synthetic validation passed including 614 s at 29.22 FPS, 30 s frozen idle and separate cleanup fault checks. Manual checks and acceptance pending. See Docs/M1_VERIFICATION.md.

- RSS follow-up complete. No sustained growth during 610 s synthetic capture. Release picker verified after permission renewal.

- M1 release UI passed with dedicated synthetic windows, source loss, retry and clean idle. See Docs/M1_VERIFICATION.md.

## M2 local perception
- Synthetic checks and live benchmark passed. OCR disabled by default. After initial denial, existing permission worked on recheck. Release UI passed both mask tests, stop and restart. See Docs/M2_VERIFICATION.md.

## M3 offline checkpoints
- Contract frozen. Lead owns Contract.swift, Router.swift, CLI, scripts and integration. Capture specialist owns Mock.swift, UI specialist owns Validation.swift, checks specialist owns Tests/Models. No live providers, permission changes or capture. Next integrate, test and review. Resume from the current branch and inspect uncommitted work first.
- Integration checkpoint. All three specialist files delivered. Scripts/run-mock.sh stopped after three simulated units. Scripts/run-mock.sh test passed four groups including concurrency and offline gates. Next add adversarial response checks, review public diff and publish feature branch only. Real adapters unimplemented.
- Contract checkpoint 10f2008 and integration checkpoint c0de9fc are local history markers. Final suite passed all five groups. The M3 feature PR is the review boundary. Resume by checking git status and the PR head before editing. Do not repeat completed setup. Await separate approval for main merge and any real adapter, credential or cost.

### M3 Flash checkpoint
Independent branch from offline baseline. Added fixture-specific cloud gate and isolated transport. Only the synthetic PNG generator was reused from the local experiment. Provider, CLI and offline checks pending. No live calls.

Flash CLI implementation complete. Offline checks passed (three Flash groups, hidden-input PTY, five mock groups, nine core checks). Production CLI disabled by default. Confirmed live CLI success at 5d36c1a with 268 total tokens and one attempt. No real capture, private OCR or files authorized.

### M3 desktop checkpoint
PR #5 merged at 7f7a736. Desktop branch starts from the identical accepted tree. Shared FlashKit at f84c535, panel and tests at f3ba742. Release build and signature verified. Three desktop groups, three Flash groups and disabled CLI passed. Release 5f8b427 passed operator verification with one synthetic GUI request in 944 ms and 271 tokens. See Docs/M3_DESKTOP.md.

### M3 selected window
PR #6 merged at 4b65c1c. The m3/synthetic-frame branch now supports explicitly confirmed original window frames. The early masked prototype was superseded. Checkpoints 304807f and 8744170 cover per-frame authorization, original PNG, real synthetic capture and offline checks. Release GUI verified a single synthetic window upload in 1,051 ms, 395 tokens. Post-fix preview layout, stop ordering and cleanup fault tests passed. See Docs/M3_WINDOW.md. No real work content is authorized for testing.

### Final extension backlog
Defer cloud image masking and advanced pixel privacy filtering to the end of the project. Preserve M2 local filters. Do not enable automatic paid sampling or actions.

### M4 simulation checkpoint
PR #7 merged at 1b6ec82. New m4/action-lab branch. Typed in-process commands only. Synthetic target whitelist, revision/time checks, plan consent, rate limits, release and audit implemented. Four test groups and a direct release UI exercise passed. Next boundary is review of any future executor and explicit authorization before system input. No system input or new permissions.

### M4 guarded executor checkpoint
Based on PR #8 at 948b596. Optimized lab build, four action groups, three injected guard groups and the signed probe build passed. The demo still uses MockExecutor.

The separately authorized AppKit probe passed foreground activation, single confirmed center mark and Esc cancellation during a local hold. Reconnection showed a stopped, released board. The probe exited after testing. See Docs/M4_LAB.md for scope. Remaining work includes controlled integration beyond this isolated board and separate approval before any system input trial.

### M4 desktop board

Branch m4/desktop-board, based on the verified tree of main 26b974f. Main app simulation, local Esc, signature and eight test groups passed. One local AppKit center click verified and allowance stayed at zero after reopening. No new permissions or system events. See Docs/M4_LAB.md. M5 has not started.

### M5 independent offline prototype

Branch m5/offline-session derives from the verified main tree at d6a9488 while PR #11 hardware routing is pending. The demo and fault tests passed with synthetic inputs. See Docs/M5_OFFLINE.md. No system integration or M5 acceptance is claimed.

Offline session follow-up. Added interactive step history and a monotonic deadline with late-result rejection. The test and interactive script paths passed. No cloud, audio, capture or system actions. PR #11 hardware routing is independent and remains open.

M5 offline task panel accepted independently at code checkpoint 62b0715. Release GUI verified 3/3 receipts, simulated interruption, manual recovery, replacement confirmation, stop and close during a long plan. SwiftPM 5.7 app build and CLI demo passed after manifest alignment. See Docs/M5_OFFLINE.md. Real media and persistent recovery remain open. M4 hardware shortcut verification remains pending separately.

M5 manual desktop recovery checkpoint 257c25b passed synthetic tests and release restart from disconnected 1/3 through fresh review to 3/3. The synthetic snapshot was deleted and absence verified. See Docs/M5_OFFLINE.md. No audio or live action integration.

M5 text plans at 9baa60d passed release rejection, expiry at 1/3, re-review and completion at 3/3. Memory board only. No audio or permission changes. See Docs/M5_OFFLINE.md. M4 hardware routing remains pending.

M5 synthetic result feedback at 46fe3e4 passed seven offline groups and the five-step release comparison. See Docs/M5_OFFLINE.md. Audio remains deferred.

UI backlog after the core flow stabilizes: default to a compact task input, status, required source and plan consent, pause and stop. Move diagnostics, test panels and logs into a separate developer mode. Preserve explicit risk disclosures and required confirmations in both modes.

M5 offline loop at 8e9f6af now routes fixed observations through M3 and validates typed mock plans before user confirmation. Eight task groups, five model groups, CLI and release GUI passed. See Docs/M5_OFFLINE.md for the remaining real-time scope. M4 keyboard hardware verification remains separate.

M5 local checkpoint on m5/session-generation from main tree 2b07f6c. SessionTransport wraps the existing offline step provider in memory. Disconnect invalidates the connection ID, reconnect rotates it, and each reply must match both generation and turn. Nine groups passed via Scripts/run-session.sh test, including reconnect before cancellation drains, stale dispatch, wrong-generation response, no replay and one explicit resumed step. No live network or new dependency. Next exercise framing, link loss and cancellation timing against a local synthetic loopback peer before selecting WebRTC or LiveKit. Release GUI and live transport remain unverified for this checkpoint.

Loopback checkpoint 7ec62b0. Scripts/run-session.sh loopback passed on IPv4 localhost only. One peer FIN to disconnected observation took 2.350 ms. One stop to worker drainage took 1.107 ms. Both had one provider call, zero committed steps and no replay. Timings include scheduling and polling (1 ms receive interval), not remote cancellation or GUI latency. Reconnect state only, no new socket handshake or payload framing tested. Next check framed synthetic replies across a new connection.

Session generation follow-up passed a new localhost TCP connection with explicit reapproval and no replay. See Docs/M5_OFFLINE.md. The application retains in-memory transport only.

M5 dedicated observation checkpoint 6265442. PR #17 merged. Ten session groups, injected Flash bridge and generated-pixel Vision integration passed. Release 44ab406 rejected capture before and after restart because screen recording preflight failed. Zero frames received. Pending current build preflight, dedicated synthetic live acceptance, and separately coordinated one-shot Flash verification. No real credential or paid request used. See Docs/M5_OFFLINE.md.

Final build 6265442 passed direct release and SwiftPM compilation. Both preflight attempts including normal restart returned no recording permission, zero frames. App closed, no settings changed. Resume on the existing build after same-app recording renewal. Follow Docs/M5_OFFLINE.md. Dot handles credential replacement separately.

Release 6265442 now passes screen recording preflight. Dedicated synthetic capture to M2, M3 mock plan and one reviewed M4 memory mark verified 3/3. Stop interrupted the next task at 0/3. Source cleared and capture idle. No additional paid calls.

PR #18 operator acceptance passed. One synthetic Flash match in 968 ms, fresh local frame to reviewed plan in 396 ms, 3/3 with one memory-only mark. Offline replay, timestamp and revocation checks passed. See Docs/M5_OFFLINE.md. Live session media remains open.

M5 TCP loopback now checks bounded versioned receipts against both connection and turn. Five fault paths rejected before mark completion. Ten default groups passed. See Docs/M5_OFFLINE.md and Docs/ADR/0001-realtime-path.md for transport gaps and the M6 synthetic window scope.

M5 independent peer fixture passed. Reconnect required fresh approval. Exact peer cancellation confirmed after synthetic worker exit, stale and missing receipts remained unconfirmed. No replay or late advancement. See Docs/M5_OFFLINE.md. Production transport unchanged.

M5 nine local process fault cases and IPv4 loopback regression passed. Delayed, omitted and previous-generation results could not advance after expiry or disconnect. A valid STOPPED received beyond the cleanup deadline remained unconfirmed. See Docs/M5_OFFLINE.md. Cross-device transport remains open.

M5 bounded observation flow passed local process testing. One active and one replaceable waiting sample, three freshness checks, stop isolation and exact peer acknowledgement verified. Nine peer regressions passed. See Docs/M5_OFFLINE.md. No desktop or remote provider enablement.

M5 macOS task integration. Synthetic task polling coalesces updates without changing the reviewed plan. Per-step freshness, rollback and source loss passed with generated inputs. Session and Vision checks passed and app type-check succeeded. Release sheet timing remains unverified. See Docs/M5_OFFLINE.md.

macOS probe mapping passed synthetic scaling, movement, focus and revision rejection with existing guard regressions. No live dispatch or new permission. See Docs/M4_LAB.md.

Host mapping checkpoint e3cbf45. Docs/TEST_PLAN.md now tracks live revision and multi-display calibration gates. ProbeMapping remains test-only at its call site. Documentation review only.

macOS live geometry. Guarded probe mapping integrated. AppKit self-render calibration passed at 2× on one display, plus movement, resizing, focus and center occlusion. Injected expiry and interrupted hold passed. See Docs/M4_LAB.md and Docs/TEST_PLAN.md for unverified scope.

macOS calibration b5276fa passed on one 2× display. Five settled ScreenCaptureKit phases, 30 synthetic marker measurements, max axis error 0.971 capture pixels. Center occlusion denied despite a visible marker. Retained-frame expiry and stop passed. No live input. See Docs/M4_LAB.md.

macOS synthetic visual click at 3642f95 passed once. Real ScreenCaptureKit red centroid to fixture-local AppKit down/up, target receipt and blue-frame verification. Four refusal cases returned zero events. See Docs/M4_LAB.md. System-wide pointer injection and global shortcut remain unverified.

## macOS home screen · pending GUI acceptance

- Default to offline task entry and manual review. Keep source, stop, errors and OCR warnings outside developer controls. No new event delivery or cloud authorization.
- `Scripts/run-session.sh test` passed 13 groups including default mode, duplicate submission, no execution before approval, archive navigation state and strict input rejection.
- Isolated release build passed. Pending in the release GUI: check empty submission disabled, submit 检查 2, confirm five steps with zero executed, confirm manually, pause/resume and stop. Close, toggle 开发者模式, verify diagnostics and sample shortcuts return, then hide them. Check small-window layout and capture stop visibility with a dedicated synthetic window only. No live capture or system input tested in this batch.

## Host visual actions · offline subset

Added confirmed scroll, bounded synthetic text and Shift-arrow chords to the existing typed lab plan. See [scope and limits](Docs/M4_LAB.md). Local action, guard and session suites passed 5, 7 and 12 groups respectively. The fake native port recorded zero starts and commits for the new actions. No real input, screen capture or permission changes. Session integration beyond the center mark and cross-process input remain unverified.

## Reviewed offline board task

The [interactive console](Docs/M4_LAB.md) completed four individually confirmed steps with four verified receipts and released state. All 14 session test groups passed including foreign approval, replacement, expiration, rate failure, cancellation, disconnect and fresh review. Separate action module compilation and session type checking passed. No GUI, live source, native input or network model was exercised.

## Draft home · dedicated source review

- Integrated the reviewed memory task with the existing synthetic observation feed in developer mode. The mock checks source validity at start, during the chord and before commit. A changed epoch, missing feed, timestamp rollback or observation outside 0–2 seconds revokes the task. New readings cannot extend the independent ten-second step expiry.
- Isolated release build and 17 offline session groups passed. Injected fresh observations produced four verified steps. Losing the feed during Shift+Right released the simulated keys with only three verified steps.
- GUI, actual capture timing and layout remain unverified. Pending manual check with only the dedicated synthetic source. No real input, frame transmission or permission changes.

## Flash synthetic PNG pair · offline

`Scripts/run-flash.sh pair-test` passed with two opposite PNGs, 2153 ms between local mock requests, zero retries, third attempt blocked and zero late publication after stop. Normal Flash module type checking passed. See [pair gates and scope](Docs/FLASH_PAIR.md). Superseded by the independent CLI below.

## Independent two-image CLI · live verified

[Operator entry and boundaries](Docs/FLASH_PAIR.md). Shared pair coordinator, CLI rehearsal, argument and terminal refusal, two budget failures, timeout, late cancellation and interrupt checks passed. Separate operator trial at 7c6ada3 passed 2/2 generated PNGs over HTTP, 730 and 454 ms, 563 tokens, cumulative peak estimate USD 0.0001878. Live capture and remote cancellation remain unverified.

## Synthetic capture handoff · offline only

[Pair handoff](Docs/FLASH_PAIR.md) passed 2/2 injected 640 × 360 PNG receipts, stale grant and source-loss checks, mid-response epoch replacement and stop. Isolated release build, pair-test, offline CLI and argument/interrupt regressions passed. The production view model has an internal feed factory. The observable trial and receiver remain test-only. No live capture, GUI or cloud operation in this batch.

## Standalone pair review state

App-side view model and SwiftUI component compiled in an isolated release build. Three offline test groups passed for per-frame consent, synchronous revocation, freshness, limits and feedback. Only the test driver is wired. GUI presentation and real capture remain pending. See [scope](Docs/FLASH_PAIR.md).

## Draft home · mounted offline pair panel

Merged main through PR #38. Developer mode now opens the local color review sheet, independently of the existing four-step board. Default mode never requests a review feed. Four injected capture groups and 17 session groups passed. Isolated release build passed and the final app linked with warnings treated as errors. Actual GUI presentation and live source timing remain pending. See [review limits](Docs/FLASH_PAIR.md).

## Offline structured visual proposals

Added a provider-neutral mock proposal boundary with a restricted text goal and synthetic indexed image. Three visual groups and 26 existing session/action/guard groups passed. Separate module checks passed. Interactive CLI harness verified 4/4 memory receipts, blocking every pre-confirmation advance. The mirrored marker moved the proposed x coordinate from 239 to 79. See the later restricted CLI trial for real model evidence. Real targets remain untested. See [constraints](Docs/M4_LAB.md).

## Single synthetic visual proposal · offline acceptance

The [independent CLI](Docs/VISUAL_CLI.md) passed injected PNG, strict schema, budget, expiry, one-shot, refusal, timeout and memory-only review checks. Existing visual and Flash tests passed. No live request or real credential used. A separate operator trial at cffe906 verified one live proposal at (240, 80) in 734 ms, 424 tokens, estimated USD 0.0001785. Zero steps executed. General planning and real execution remain unverified.

## Model proposal review

The observable four-step review state is wired to the synthetic plan CLI. Seven binding and failure checks passed alongside offline CLI 4/4 and the existing visual regressions. No additional cloud request. Home screen wiring and GUI acceptance remain pending.

## Draft home · proposal review through PR #42

The main task field routes constrained visual goals to ProposalReview using the offline RasterPlanner and a new synthetic board. Pause discards the grant and requires fresh planning. No capture feed or cloud credential is connected to this path. On the target Mac 19 session groups, 3 visual groups, 4 capture-pair groups and isolated release compilation with strict signature verification passed. The [GUI checklist](README.md#home-visual-review--draft-gui-checklist) remains pending. No GUI launch or live model call in this batch.

## Short visual goals · offline console

In `Scripts/run-session.sh interactive`, use `visual click red` for one click or `visual scroll blue 3` for a click followed by scrolling at that marker. Both colors are available and line counts are 1–8. Confirm and advance each token separately within ten seconds. The synthetic board uses no system input. `Scripts/run-session.sh short-test` passed 1/1 and 2/2 receipts, syntax, source, frame, age, stop and replay checks. The existing four-step model contract is unchanged. No GUI or live model trial.

## Draft home · variable-length visual review

The home field now accepts the same offline short goals as the console. The reviewed total follows the accepted plan. `Scripts/run-session.sh home-short` verified one and two receipts, coordinate previews, pause and fresh tokens, approval gating, expiry, invalid count and four-step routing. At code checkpoint 1b2d242 (remote 29d25ed), the isolated arm64 release build and strict ad hoc signature verification passed. The recorded home-short results above cover the same source tree. No app was launched. GUI checks remain pending in README.

## Draft home · selected synthetic preview

Code 05db34f passed isolated arm64 release build and strict signature verification. The live-marker session test injected color metadata and checked missing feed, eight revocation paths, mirrored placement, two independent receipts across updates and queued revocation. The app samples only the dedicated helper while a lease is active. No cloud request or native action. GUI and actual capture integration remain unverified. PID fixture signatures and target pin passed static checks. No new standalone permission result or mouse delivery.

## Dedicated preview receipt guard

The capture view model exposes a one-use local marker lease on explicit request. Only the running app-owned helper at 640 or 960 width can supply a snapshot. The color ordering maps to a generated memory board. The capture callback does no planning. The lease checks the reviewed epoch, window, width, two-second freshness, ordered arrivals and the cumulative count of preview overwrites and conversion failures. A new counted loss invalidates review even if the next color looks unchanged. No claim is made about frames the OS never reported. A ten-second plan lifetime starts at the observed arrival. A stopped or invalidated plan cannot accept a pending receipt. Discarding a receipt does not undo an already completed memory action.

At 0a9a3bb, `Scripts/run-flash.sh marker-test` passed with generated 640 × 360 images, ten preview updates, two explicit memory approvals and nine lifecycle faults, including loss after worker completion. Isolated release build and strict signature verification passed. No live capture, cloud inference, GUI interaction or system input was tested. Home presentation remains in draft PR #31.

The draft home now calls the shared PR #44 lease directly for live goals. The live-marker regression passed after integration. Approval starts from the sampled frame time. A reported preview loss cancels the plan. Replan with a fresh source instead of retrying the old token. The combined GUI remains unverified.

## Optional local marker replanning

At c324630, `Scripts/run-session.sh replan-test` passed eight injected scenarios. The opt-in follow path replaces an unconfirmed suggestion at most once on a fresh same-source color reversal. It invalidates the old token, preserves the original deadline and requires fresh approval. Loss, expiration, pause, another reversal or any prior confirmation prevent replanning. Existing stage callers still stop on reversal. This is a local constrained memory plan, without external inference or system events.

## Home operator attempt and recovery

Release 463821a opened with developer mode off. After the operator-approved permission update and restart, only SkyAgent Synthetic was captured at 960 × 540. The 15 FPS run stopped after 307 received, 9 overwrites and zero conversion failures. The 5 FPS run showed the live scroll goal and first approval control but revoked the plan before two receipts. It stopped at 163 received, 2 overwrites and zero conversion failures. Both returned to idle with no source, preview or FPS. No cloud request. Revocation coincided with preview loss but the precise trigger was not instrumented.

The updated sheet binds only after explicit frame selection. The home-follow injection test passed deferred binding, one local suggestion update, cooldown, stale token rejection, fresh confirmation and manual recovery. Live two-step completion on the updated build remains pending.

### PR 31 — continuous local workbench (draft)

Home now routes bounded Chinese label commands to a dedicated 5 FPS helper capture with 2 Hz OCR and lower-half filtering. Two stable observations establish a plan. Source, sequence, conversion failures, OCR loss, age (2 s) and plan lifetime (10 s) gate approval. Preview mailbox replacement is independent of OCR continuity. Each step requires both a verified simulated board receipt and a later observation of the same target. The later observation checks location only. A moved target can replace an uncommitted plan once. After submission, interruption stops the sequence without replay.

Offline verification on Mac passed. The workspace suite exercised strict proposals, 1/2/3-step receipts, twelve lifecycle cases, and on-device Vision on a generated 960×540 image with three labels and 2/2 checked steps. Session, home-follow, home-short and marker-test regressions passed. Isolated arm64 Release and strict local signature verification passed after fixing a module visibility error. Live GUI, actual continuous ScreenCaptureKit workbench timing and stop cleanup remain pending. No remote inference or system input was tested in this batch. See Docs/TEST_PLAN.md.

### PR 31 — multi-target development checkpoint (local, pending batch acceptance)

The Home composer now accepts ordered sequences and explicit left-to-right selection. Examples are `先搜索 B，再筛选，最后查看详情并滚动 3 行` and `从左到右点击搜索、筛选、详情`. Only the three dedicated labels, sample A/B, bounded scroll and Shift+Right are eligible. The local layout provider emits the existing structured proposal format. No external provider is enabled. The program is capped at four targets, eight actions, eight planning attempts, two automatic relocations overall and 45 seconds. Each target retains its ten-second bound. Only an uncommitted target can recover once on explicit request. Pausing before a target is committed allows editing the remaining suffix. Current-target partial effects stop the workflow on interruption.

The same memory board survives target changes. Every step requires fresh approval, a verified board revision and a newer observation. Completed goals supply the next request with a receipt prefix. Spatial mode reevaluates only unfinished goals. Old planning tickets cannot approve anything after cancellation. The diagram represents eligible region positions, not captured pixels.

Only Swift type checking was performed on the multi-target extension. Prior single-target test and isolated build results do not cover this revision. Next batch should exercise reordered layouts, partial updates and recovery, late proposals after stop, and one end-to-end run on the permitted dedicated helper. Keep PR 31 in draft until GUI acceptance.

### PR 31 — optional Flash layout advice and action correlation (development only)

Home remains offline by default. For a stable, uncommitted target the operator may explicitly request a single DeepSeek comparison of the current synthetic layout. The transport receives only allowlisted tag centers, a bounded action intent, the completed step count and an opaque request ticket. Pixels, raw task strings, OCR transcripts, timestamps and source IDs stay local. The local binding includes source generation, frame ID, observation sequence, timestamp and current approval. An old approval is revoked before dispatch. A successful reply must exactly match the permitted action grammar and coordinates. The returned point is checked again against current observations, then a new manual approval is required. This path is constrained advice, not free-form planning.

The workbench reserves an estimated USD 0.0005 per attempt, up to four slots per process, independent of other tools. Failed or cancelled requests consume the slot and may incur cost. Only accepted replies contribute to the displayed usage estimate. Provider retries are disabled. A stopped request cannot advance the board. Remote cancellation and billing cannot be guaranteed. A fresh operator decision is required for another target. Explicit local recovery remains available once for eligible pre-commit interruptions.

Memory actions now match execution receipts to approval ID, board, revision and step before requiring a newer observation from the same source. An interrupted or unverified dispatch cannot continue. The receipt and later observation must arrive within three seconds.

Incremental Swift module/type checks only. No credentials accessed, cloud call, real input, GUI run, signing or full regression. Deferred batch acceptance should cover injected provider success and mismatches, cancellation during transport, late replies, target movement, exhausted slots, partial-effect interruption and replay of an older same-kind receipt. Keep the branch in draft pending runtime verification.

### Controlled dispatch checkpoint (local only)

The dedicated workspace pins its live child PID, exact window number, window bounds and source epoch. It queries only that window. Missing identity blocks dispatch. A changed binding invalidates the plan. An injected reading without a window stays memory-only. Before consuming approval, compare the typed click, scroll, sample or Shift+Right parameters against the actual lab plan, revision and approval. Recheck the observation sequence, timestamp, label region and one-second dispatch freshness. Correlate the existing release and receipt checks with that dispatch.

The host chooses the executor. Memory is the only enabled route. A system request fails closed. PR 30 pins a signed ClickTarget parent, not the SyntheticPattern helper. Its signature, permission, focus and ownership gates remain separate and unmodified. No native input implementation was imported. Window bounds here are for invalidation only and do not prove foreground ownership or calibrate host clicks.

Incremental action/session module compilation and app type checking passed. Runtime window metadata, interruption and UI verification remain queued for the combined batch. No permissions, GUI, system input, signing or cloud calls in this increment.

### ClickTarget backend seam (development only)

Added an internal one-shot adapter for the separate ClickTarget fixture. It accepts a single reviewed click matching the observed red centroid, double-checks an injected host snapshot, uses the existing BoardTask validator, and matches approval, board, revision and release before accepting a simulated receipt. Stop consumes the session. The system route rejects before staging. SyntheticPattern cannot supply a workspace approval to this adapter.

Only Swift type checking passed. The signed controller must still provide authenticated live snapshots and independent AX/post evidence. No production bridge supplies that evidence yet. No controller launch, event posting, GUI or real feedback verification. A future native result must independently verify the fixture down/up pair and a fresh blue marker, never substitute a memory receipt.

### PR 31 — execution integration checkpoint

Home and the isolated click adapter share a consumable reviewed dispatch. Pre-submit multi-target observation gaps can invalidate and rebuild the local suggestion once on the same source, preserving completed goals, budget and deadline. Pending and post-dispatch failures stop with a reconciliation warning. Signed ClickTarget attachment and zero-event pipe handling are isolated from SyntheticPattern. The controller preflight must be recent and independently provided by the benchmark host. There is no ordinary app launcher or enabled system delivery. The local visual fixture now shares the centroid and receipt verifier.

Incremental action/session module compilation and app plus visual fixture type checking passed. No runtime regression, GUI, capture, cloud, signing, permission change or system event was run. See Docs/M4_LAB.md for batch acceptance and host handoff limitations.

### Home integration draft after db47c2a

Paired benchmark host and dedicated controller handshake connected in 32d55d2. Added neutral frame refresh, Home revocation reasons, separate preview and OCR counters and explicit feedback on rejected layout requests. Swift type checks for normal and benchmark paths and shell syntax only. Integrated tests, packaging, signing, permissions, real GUI, controller transport, delivery and post-receipt vision remain unverified for this candidate. Native posting locked. See Docs/TEST_PLAN.md and Docs/M4_LAB.md for the deferred pass.

### Draft workspace capability and delivery boundary

After af3cf7d, Home checks remaining actions against the operator scope, planner and backend before staging. Each approved step is rechecked. The workspace route is memory-only. ReviewedDispatch now has a separate locked workspace path with a scoped command, release watchdog and per-action evidence checks. The platform port and independent system authorization are absent. Model suggestions cannot enable it. Only Swift module compilation and app type checking were performed. See the deferred checks in Docs/TEST_PLAN.md.

### Draft candidate for grouped acceptance

7c18e08 binds the paired controller to explicit two-phase consent and live peer identity. Home adds per-task optional layout review, window pause with teardown, fresh restart, cancellation during startup, and clearer refusal messages. Normal and benchmark Swift type checks passed along with controller and target type checks. No build, signing, GUI, cloud or input verification performed. Native delivery remains locked. See Docs/M4_LAB.md and Docs/TEST_PLAN.md.

### PR 31 — Home and local workbench GUI accepted

Release 86980a6 passed the grouped Home checks with dedicated live capture, two 2/2 reviewed memory tasks, movement invalidation, pause, explicit recovery, stop during verification, cleanup and an idle 4/4 example. Intermittent label loss may require fresh review. See Docs/TEST_PLAN.md for measurements and remaining cases. The separately signed controller lacks independent AX and posting access. Real system delivery stays disabled and unverified. This milestone covers local review only.

### Paired controller build stability

A separate Release build and a host-only rebuild both passed strict pair verification. The controller and ClickTarget retained identical SHA-256 digests, file identities and modification times. A build-mode change and a controller source change each invalidated reuse. The new read-only independent preflight on the prior acceptance pair reported AX false and post false (exit 3). This result blocks input. No permissions were changed and no events were sent. Permission persistence after a future grant remains unverified. See Docs/M4_LAB.md.

### Rotating workspace labels

Reproduced SEARCH at confidence 0.5 in the middle column at both backing scales using the original AppKit renderer. Kept the 0.75 acceptance threshold and changed only the dedicated fixture typography. `bash Scripts/run-session.sh rotation` passed 18/18 target placements across three rotations and 1×/2× offscreen rendering at 960×540 output, using the workspace half-frame mask, Vision and the production target gate. This does not verify live ScreenCaptureKit resampling. Independent controller preflight still returned AX=false and post=false, with no system delivery.

### Workspace observation lifetime

The workspace samples its own child at the metrics cadence and on review reads. Each observed move, resize, disappearance or identity change invalidates the prior observation generation. Require a later capture timestamp before accepting OCR again. A move and return entirely between samples cannot be detected. The gate uses the capture layer's timestamp (arrival fallback if display time is unavailable).

`bash Scripts/run-session.sh window-epoch` passed delayed/future readings, identity and geometry transitions, reset and rejection of an actual review token after simulated move/return with zero verified steps and released state. App sources typechecked. Live GUI retest pending, no system events.

### Continuous visual conditions and verified-step recovery

Home supports visible-label and left-of conditions for the dedicated workspace. Local review checks both initial observations and revalidates before and after submission. Pausing a released, locally verified partial goal invalidates consent and keeps the memory receipt. Recovery checks two new observations and requests new consent without replay. The isolated click proof now requires two matching post-ACK frames and preserves the displayed route after teardown. See Docs/TEST_PLAN.md for offscreen Vision, memory, failure and injected-receipt results. Native posting remains locked and unverified.

### Local named-window planning

Home now accepts per-capture local text targeting with explicit half-window selection. Exact user selectors map to opaque slots before layout planning. The local provider and memory execution use the existing reviewed plan, generation, interruption and receipt checks. No direct cloud advice, raw screen transfer or real input is available to this task. Two offscreen Vision layouts passed 3/3 steps each. See Docs/TEST_PLAN.md for negative cases, remaining live GUI acceptance and separate controller requirements.

### Grounded instructions

Candidate 00bda18 binds a bounded local Chinese request to the currently observed window generation, turns visible target mentions into anonymous goals, and reuses the provider-independent typed layout and memory review flow. Offscreen Vision and injected-provider tests passed. Release built and signature verified. Live GUI blocked by the locked Mac. No system input, cloud calls or credential access. See Docs/TEST_PLAN.md for the pending pass.

- Selected-window feedback now gates each memory approval through an injectable local/mock provider. New step-feedback regression and both host type checks passed. Controller teardown retains the last safe protocol milestone. Locked Mac prevented live GUI validation. Independent AX/post not rechecked, zero system deliveries. See Docs/TEST_PLAN.md.

- Home selected-window review now uses a task-bound M3 router with injectable local/mock planning, generation invalidation and a non-renewable decision allowance. Offline integration and ordinary Home type checking passed. Live capture and real model planning were outside this check. The locked controller candidate remains separate.

- Home now offers per-task resident Ollama visual review for the dedicated synthetic workbench only. Disabled by default. Offline loopback receiver and Home type check passed. Real model latency, results, GUI interaction and server-side cancellation remain unverified. No changes to the independent controller or cold-load draft.

### Home · optional DeepSeek step review
Home type check and offline flash-steps passed with two distinct images and two confirmed memory receipts, invalidation and shared request accounting. Explicit synthetic workbench grants only. No real cloud, credentials, live capture, GUI or native input tested here. The dedicated controller candidate remains separate.

### Ordinary selected windows · read-only Home

Home type check and window-readonly passed with offscreen Vision and synthetic window metadata. Read-only review is the default for an active opt-in window task. Simulation remains separate. No live GUI, personal capture, cloud, or native event delivery tested.

### Isolated release preparation

Added an ordinary release candidate output and sealed-build reuse check.
Build inputs include source files, build scripts, compiler, SDK and configuration.
Only the input digest is bundled. A matching ordinary build is signature-verified
and reused without another signing operation. Changed inputs require rebuilding.
Ad hoc signing still does not guarantee permission continuity across code changes.
Operator acceptance remains pending and the dedicated controller candidate is
unchanged.
Verified full staged Release build, unchanged signature reuse, input mismatch and
signed-code corruption rejection, restoration and invalid-argument rejection.
No live GUI, permission changes, capture or controller posting. Candidate is
available at the documented release-candidate location for later acceptance.

### Home task revision

Selected-window read-only and simulation panels now return the original typed
task to Home through an explicit edit action. The current review stops first.
Stale panel callbacks cannot replace another task. Resubmission requires a new
observation binding and creates a new task identity. No task text is archived by
this edit path. Final combined GUI and Release acceptance remain pending; the
staged Release above predates this Home edit increment.

### Installed Home GUI accepted on dedicated synthetic targets

Verified the installed f4ef4a8 Release through normal UI after recording renewal:
real selected-window capture, 2/2 separately confirmed memory effects with newer
observations, movement invalidation, ordinary-window read-only coordinates,
review acknowledgement, draft editing and fresh resubmission, and stop/reset.
Detailed evidence is in TEST_PLAN. No cloud or native events. Home is idle with
no source; the dedicated fixture is stopped. Live providers, global hardware
stop and PR53 native posting still need their separate acceptance.

### Controller handoff guard alignment

Source comparison found that the frozen PR53 candidate already contained three
guards absent from main. Restored those guards on an independent main-based
branch: cancellation recheck after permission-preflight suspension, a
process-wide native-attempt reservation consumed only by its exact child
Process, and fresh host/controller signature verification before fixture COMMIT.
The ordinary app now explains an exhausted attempt explicitly. Native posting
remains false and the frozen candidate's files and binaries are unchanged.

The dedicated click chain has PREPARE/COMMIT, target/focus/point checks, matching
receipt and two subsequent visual frames. This is separate from ordinary Home.
Home's workspaceSystem tool set is empty and WorkspacePort has no production
implementation. Ordinary task click/scroll/type/chord system execution is not
implemented or accepted by this change.
Verified incremental type checking for the action module, ordinary Home, paired
Home and dedicated target. No runtime native behavior is claimed.

### Local native test resumed from PR67

Created independent worktrees from main 8826f23 while preserving the old checkout
and frozen PR53. Built the dedicated own-window candidate, obtained its scoped
Accessibility approval through normal settings, and verified positive runtime
AX/post checks after restart. Fixed its inactive startup with a launch-delegate
and explicit idle focus button. The corrected candidate made one approved center
click submission attempt, then reported unknown with a red marker. No matching
down/up receipt was accepted and no retry occurred. The test exited.

Recorded the boundary in LOCAL_NATIVE_ACCEPTANCE. Added source-only stop-cause
and matching-callback counts, typechecked without another live run. Ordinary
Home and old controller gates are unchanged. Native reception and cross-app
control remain unverified.

### Native mouse routing correction

No-posting AppKit checks reproduced windowNumber zero on the old raw mouse event
and preserved explicit window association on the new event construction. The
center-click branch now uses window-local coordinates and NSEvent's official
window-number constructor before extracting and posting the CGEvents. Shared
event number, token, permission/focus checks and one-use gate remain intact.
New object-level regression and executable compilation passed. No new native
attempt occurred. The cause of the prior unknown receipt is not conclusively
proven and live reception remains unverified.

### Native own-window mouse and keyboard accepted

After the user's explicit clean-install/exclusive-foreground authorization,
installed only the precompiled PR69 test binary and renewed its own
Accessibility permission through normal UI. Runtime AX/Post were positive.
One fresh mouse-center attempt produced the matching down/up receipt and blue
marker. A separate fresh process passed one Space down/up receipt. Both used
actual process-targeted CGEvents. No old uncertain action was retried.

Cleaned one old installed app, four old SkyAgent AX entries and one recording
entry, preserving sources, archives, frozen candidates and all other apps.
Both trial processes exited and no SkyAgent process remained. Dot may resume
the other project's foreground work. Generic cross-app/Home execution is still
unverified and is not enabled by this test. See LOCAL_NATIVE_ACCEPTANCE.

### Home task draft recovery (independent of native authorization)

The existing archive covers only the legacy offline sample session. Ordinary
Home previously cleared the submitted input and most routes lacked an original
draft for editing. Added a bounded in-memory recent-draft menu and preserved
the exact user instruction for existing workspace edit callbacks. Restore only
fills an empty composer; it neither reads a window nor starts a task. New
submission resolves the current source and requires fresh review. No request,
image, OCR, credential, provider choice or authorization is retained in the list.

New home-drafts checks passed for close/edit/recovery, fresh request identity,
five-entry and 4096-byte retention limits, deduplication, explicit clear,
non-overwrite and fresh-source resolution after a source change. No foreground,
system permission, native input or cloud call was used. GUI operator acceptance
is not claimed. See HOME_DRAFTS for the exact retention boundary.

### Home layout-worker exit tracking

Code review found that cancellation cleared the layout-worker reference before
a synchronous provider necessarily returned. Pause/recovery or target relocation
could therefore overlap replacement work. Retain the per-review slot until
actual exit, publish its busy state, and prevent resume/edit replacement while
it drains. Relocation waits without consuming another request attempt. Stop
still immediately revokes the token, pending request and board; late output
cannot stage a plan or advance execution.

The new planner-drain test uses a manually released synchronous provider that
ignores cancellation. Pause, stop, timeout and relocation all passed: no accepted
late result, no receipt, maximum one concurrent layout call per review, and a
new frame plus explicit review required for replacement. Ordinary app modules
were typechecked, including the Flash branch. No real capture, GUI, native
input, system permission or model call was used.

This is per-review admission control, not forcible termination of arbitrary
provider code or a process-global worker limit. A provider that never returns
keeps this review blocked; closing a task is not proof its synchronous work
ceased. UI rendering remains for the next planned GUI acceptance. Frozen PR53
and the blocked PR71 test are unchanged.
