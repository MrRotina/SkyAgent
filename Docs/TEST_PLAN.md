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

## M1
Run Scripts/test-core.sh and Scripts/build-app.sh release. For a local test with existing consent, run the following from the repository root.

```sh
SYNTHETIC_TEST=1 ./Scripts/build-app.sh release
build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent
```

Do not interact with the picker during the benchmark. The instrumented app selects only generated child windows by PID, tests switching, disappearance, restart and stop, then measures 15 and 30 FPS with identical moving bars. It prints aggregate metrics only. Check for frozen frames or cumulative memory growth, record final counters and observe 30 seconds of idle. Separately check manual settings, denial and display exclusion on an authorized nonprivate desktop.

For cleanup fault injection rebuild with both CLEANUP_FAULT=1 and SYNTHETIC_TEST=1, then run the same benchmark executable. Expect 640 px width and both injected errors with retry enabled.

## M2
Run ./Scripts/test-core.sh and ./Scripts/test-perception.sh. With existing capture permission build the synthetic release as in M1, then run M2_ONLY=1 build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent and sample process RSS every two seconds. Verify repeated upper-left label recognition, masked lower half, movement and session isolation. For ordinary release run ./Scripts/build-app.sh release and open build/SkyAgent.app. Refresh sources. If allowed, run build/direct/release/SyntheticPattern, refresh and select only SkyAgent Synthetic. Choose 5 Hz OCR and lower mask. Check live counts and stop clears observations. Never expand to a display.

## M3 offline
Use ./Scripts/run-mock.sh for the demo and ./Scripts/run-mock.sh test for the independent suite. Confirm three successful simulated units and a fourth-request stop. Verify denied routes never invoke a spy, malformed replies cannot become results, and a timed-out worker cannot release its slot until it exits. See M3_VERIFICATION.md for scope.

## M3 Flash

Run ./Scripts/run-flash.sh test then python3 Scripts/test-flash-input.py. Run ./Scripts/run-mock.sh test and ./Scripts/test-core.sh for regressions. Confirm the no-argument build exits disabled. Do not run a paid trial as part of automated checks. See M3_FLASH.md.

## Desktop model panel

Use ./Scripts/run-flash.sh desktop-test for the in-process SwiftUI layout and injected state checks. Use ./Scripts/run-flash.sh test for transport regression. Follow M3_DESKTOP.md for manual acceptance, keeping capture idle.

## Manual window bridge
Run ./Scripts/run-flash.sh bridge-test with generated pixels. Test only the dedicated helper for actual capture. See M3_WINDOW.md for the existing-permission check and separate operator trial.

## M4 simulation
Run ./Scripts/run-actions.sh test and build with ./Scripts/run-actions.sh. In the lab only, plan a mark, confirm a board clear, then press Esc during a simulated hold. Confirm the latch, release and unchanged completion count. See M4_LAB.md.

Run ./Scripts/run-actions.sh guard-test with the injected board only. Do not enable live Accessibility or send OS events for this test. See M4_LAB.md.

## macOS host visual mapping acceptance

Follow [ADR 0001](ADR/0001-realtime-path.md) on the dedicated synthetic probe only. The [injected geometry regression](M4_LAB.md) passed at e3cbf45. In Sources/ActionLab, Guarded.swift defines ProbeMapping. GuardedExecutor.check now requires ProbeMapping to agree with Surface.point for the fixed logical probe grid. NativeBoard.swift supplies snapshot(), owns(_:) and validate(). Preserve these checks. Coordinate conversion cannot authorize input.

Remaining checks after [single-display calibration](M4_LAB.md), with no event dispatch

- [ ] Bind fixture identity, capture epoch, frame timestamp, pixel crop and content rectangle at observation. Exclude title bars, borders and preview padding. Reject unknown transforms.
- [ ] Move and resize restoration and focus transitions passed on one display. Verify revision changes across displays, backing-scale changes, minimization and close.
- [ ] Repeat the center and four corner pixel checks beyond the tested 2× display. Record maximum error in source pixels for each available scale, including mixed-scale displays and negative origins. Mark unavailable layouts untested. Reject ambiguous spanning geometry.
- [ ] Point ownership passed under a second synthetic window. Verify the complete authorized probe execution path independently. Reject occlusion, changed identity, stale frame and revoked permission. Require a fresh observation and review after invalidation. Record counts and errors only.

Separate gaps remain for release task-sheet polling, physical emergency shortcut routing and cross-device cancellation. No live mapping or general application control is certified here.

Single-display follow-up in [M4 lab](M4_LAB.md) covers settled borderless placements with real window-only capture, center occlusion, retained-frame expiry and stop. Still open are continuous geometry changes during a live stream, cropped or padded content, mixed display scaling and an independently authorized input test.

### Home workbench batch

Run `bash Scripts/run-session.sh workspace` for generated pixels, local Vision and injected lifecycle faults. Companion modes are `test`, `home-follow` and `home-short`, plus `bash Scripts/run-flash.sh marker-test`.

Pending single GUI pass on a permitted build, cloud off, dedicated synthetic helper only.

1. Start the workbench with a typed draft and check it survives. Confirm only SkyAgent Synthetic is selected, local OCR is active and the model sender is unavailable.
2. Generate `点击 搜索 输入 A`, read observations and approve each step. Check stable preview refresh, 2/2 receipts, released state and no external effects.
3. Wait for a label rotation before first approval. Require new coordinates and fresh approval. After a partial commit, movement must stop without replay. Pause before a step, resume with fresh review, then cancel.
4. Stop capture during review. Check invalidated approval, cleared preview and source, zero FPS, helper exit and no late actions. Do not fall back to another window if permission or the helper is missing.

### Deferred integrated Home acceptance

- Record a single candidate commit and artifact identity. Earlier 5 FPS observation saw 163 frames, two preview overwrites, zero conversion failures and an initial scroll approval. The reason for revocation before two receipts was not recorded. No causal attribution is established.
- First obtain both memory receipts on the dedicated synthetic source. Record approval age, preview overwrites, conversion failures, OCR sequence, replacements, failures and first interruption reason separately. A preview overwrite alone does not prove an OCR gap.
- Then move the target, change source and stop during planning and after dispatch. Check stale results, release, expiry, reapproval, and no replay of completed or uncertain actions. Check layout consent against the exact latest observation and default cloud off without sending a request.
- Use the separate paired candidate described in M4_LAB for zero-event acceptance only. Verify focus, occlusion, stale ticket refusal, cancellation and cleanup. No system mouse success can be inferred. Native delivery remains locked and requires separate review and acceptance.

### Workspace tool negotiation and recovery (deferred)

- Use a restricted provider and a multi-goal request whose final goal needs a missing tool. Require rejection before generating a plan, reserving budget or committing the first click. Remove the unsupported suffix while paused and require fresh positioning and approval. Repeat on a capability change during planning.
- Keep the board's sample A/B and Shift + Right limits. Confirm each step separately. A first-step precommit refusal may allow one explicit recovery on a newer observation. A partial target, uncertain delivery or unconfirmed release must never restart automatically.
- Verify that the workspace system tool set stays empty and the isolated fixture stays click-only. No system endpoint is installed. Future acceptance requires a separately scoped signed implementation of WorkspacePort, its own per-step grants, target and geometry attestations, and controller-side release deadlines. Do not redirect this to ClickTarget.
- Future proof requires a matching single receipt plus a later observation with a measured change. Reject a wrong click count, mismatched scroll delta, wrong sample or selection, stuck modifiers, stale focus or replayed nonce. Exercise stop before and after commit. No real delivery or effect measurement was exercised in this batch.

### Home candidate after 100da89

Use one pinned build for the deferred GUI batch. Check cancelling startup during source discovery and while the stream starts, teardown errors, pause with a cleared preview, explicit restart of the same window, title/identity mismatch refusal, changing source and shutdown. Use only dedicated synthetic windows. In the synthetic workbench verify local-only default, optional per-task DeepSeek layout review, separate one-use consent and clearing on task or source change. No network call is needed for these checks. Follow the existing two-step and controller checks separately.

### PR 31 grouped acceptance — offline pass

Local candidate `86980a6` and GitHub candidate `69b7f6f` share tree `3de4f61fb9b2ebb05f170e0c4e5c8dd5eb2de9bf`. All five offline runs exited 0.

- `run-session.sh workspace` exercised on-device Vision with a generated 960×540 image, three targets and 2/2 verified memory steps. Separate injected cases covered one-, two- and three-step receipts and twelve interruptions.
- `run-session.sh home-follow` and `home-short` passed plan replacement, stale approval refusal, cooldown, recovery and one- and two-step review.
- `run-flash.sh marker-test` passed ten preview updates, two memory receipts and nine lifecycle faults.
- An untracked local harness passed fourteen checks using injected observations and a controlled clock. Three targets produced four unique verified actions. Missing tools blocked the prefix. System execution was locked and fixture scope limited to click. Two preview overwrites preserved OCR approval. OCR replacement revoked it and explicit recovery created a fresh review.

Live capture, release GUI and system delivery remain unverified for this candidate. The cause of the earlier live revocation is unresolved.

1. Build and sign one pinned Release candidate for the GUI pass. Keep cloud off. Capture only the dedicated synthetic window and obtain two reviewed memory receipts. Record the first revocation reason, approval age, preview overwrites, conversion failures and OCR continuity separately.
2. Check stop, release, source cleanup and target movement before and after approval. Require fresh review and no replay.
3. Separately verify the paired signed host, fixture and controller, existing permissions, focus, ownership, freshness and zero-event cancellation per M4_LAB. Native posting is locked in this candidate. Only after separate reviewed enablement and a verified rebuild may the operator approve one ClickTarget click. Require one down/up receipt, subsequent visual confirmation and cleanup. Stop on uncertain delivery without retry.

### PR 31 Release GUI results — dedicated synthetic source

Verified the ad hoc signed macOS Release built from local 86980a6 (GitHub 69b7f6f). After the initial capture preflight failed, the operator-approved recording entry was renewed for this exact app. The relaunched app captured only its own SkyAgent Synthetic window. Developer mode started off and planning remained local throughout.

- Live ScreenCaptureKit, 960 × 540, configured for 5 FPS with local OCR at 2 Hz. Filter click and scroll completed 2/2 with one mark and three lines (observations 107–110). Search click and sample A completed 2/2 after explicit relocalization (147–150). Both reported release. All effects were in memory.
- Intermittent SEARCH detection remains a limitation. During one earlier run the label was missing or unstable at observation 27. After recovery one mark was verified, then a changed target stopped step two at 53. A separate attempt showed only two eligible labels before recovery. No OCR worker failure was reported. These results do not establish why the older build stopped.
- Details review paused at x=43. Resume required new approval at x=147. Movement to x=250 revoked the old approval and regenerated the plan. Stop at observation 199 while awaiting post-receipt vision left 0/2 verified and a visible reconciliation warning. No subsequent advance occurred before capture shutdown. An artificially delayed controller response was not injected.
- Final metrics showed 628 received frames, six preview overwrites, zero conversion failures and preview P50/P95 of 21.5/34.7 ms. Sampled diagnostic rows showed zero OCR replacements and failures. Two post-stop reads showed 0 FPS and frozen counts. Source and preview cleared, helper exited, developer mode was turned off.
- With capture idle the visual example prefilled the task without submission. Four operator confirmations completed the memory click at (239,79), scroll, sample B and 100 ms Shift+Right. The UI confirmed 4/4 and released keys.

The separate benchmark host, controller and ClickTarget passed signature and pairing checks. The controller's independent LaunchServices preflight returned AX false and post false. A direct shell process reported true for both, which cannot establish independent trust. Native delivery remains source-locked. No controller click, controller focus or post-delivery visual proof was accepted. No user window, cloud service or system input was used for the task. Ordinary-window restart, startup cancellation and remaining extended GUI checklist items are still pending.

### Conditional workspace and post-ACK visual checks

Run `bash Scripts/run-session.sh conditions` on the development Mac. No screen access, model credentials or event posting is needed. Verified on this batch:

- Offscreen AppKit workspace renders through the perception pipeline and local Vision. The first layout does not satisfy the rule, one matching observation is insufficient, and two matching observations allow review. Four explicit approvals across two goals produced four memory receipts reconciled with subsequent frames. Input and Shift+Right remain local samples.
- Rejected malformed or negative predicates. Tested missing and duplicate labels, source change, timeout, stop, pause and interruption after submission. Verified a new token after pausing on a verified prefix, with receipt revisions 1, 2 and 3. Five negative resume cases covered stop, missing target, source replacement, expiry and loss of the reference label.
- Injected the controller wire receipt into the real proof parser with generated pixels. Only a matching ACK and two fresh, distinct blue frames verified. Wrong source, generation, duplicate frame, cancellation, mixed markers, reversal, timeout and wrong approval stayed unverified. The native posting policy is unchanged and disabled.
- Typechecked the app and benchmark host with freshly compiled actions and session modules. No new GUI, live capture, signing, paid cloud request, real controller or system input trial. The prior independent negative permission result remains the latest evidence.

Pending operator pass on a single eligible build: use the README example, check the transition to review, move the dedicated window while paused, reject the old approval and stop. Independently require the signed controller, its own permissions, target and operator gates before any actual delivery. Do not count injected proof as a native click.

### Selected-window text targets

Run `bash Scripts/run-session.sh window-query`. The development Mac passed these checks with AppKit drawing to memory and Vision on masked 960×540 images. No desktop capture or GUI was used.

- REPORT and ARCHIVE swapped columns and rows. Each layout completed two goals with three approvals, memory receipts and newer observations. The lower label stayed masked. The original second layout yielded ARCHIVE confidence 0.5 and correctly stalled. The selected-window mode now re-reads at most two small crops per image. It requires one exact matching string, confidence ≥0.75 and ≥80% overlap relative to the larger box. Only the original filtered rectangle is used.
- Exact match, left/right disambiguation, malformed syntax, overlap, low confidence, step limits, absent source, altered provider ticket, source replacement, loss of target, stop and unresolved delivery all exercised. The injected provider saw no window identity, diagnostic counters or OCR labels. Its request could not construct a Flash advice input.
- Both app configurations typechecked with refreshed perception, action and session modules. Still pending live GUI acceptance on a dedicated synthetic window with existing recording permission. Verify off by default, half selection, original preview, no image-send button, read/confirm, geometry invalidation, stop and restart without inheriting the switch.

Keep real actions separate. Selected-window tasks have no system tool grant. The independent mouse trial still requires its own approved build, target and controller signatures, independent AX and post trust, foreground ownership of the visible point, fresh generation, one approval, one matching receipt and two fresh effect frames. Never retry an uncertain submission. The prior negative independent preflight remains the last evidence. No real input was attempted.

### Grounded instructions — candidate 00bda18

- `bash Scripts/run-session.sh instruction` passed the Home entry with three previously unknown labels, six individually approved memory actions, dynamic spatial reorder after one verified goal, and rejection of the superseded ticket. It also exercised ambiguous and missing targets, unsupported language, stale frames, changed source, delayed and tampered provider responses, stop, unknown effect and relocation exhaustion. Fixtures used a local provider with injected faults.
- `bash Scripts/run-session.sh instruction-vision` passed ten observations from the offscreen 960×540 workbench renderer through masked local Vision, the Home submission path, local structured plans and six memory confirmations. Three goals finished with release and zero advisor calls. Observation times and operator confirmations are simulated. This does not establish live timing or system effects.
- Both host variants typechecked. The release app built and passed strict signature verification. The desktop tool reported a locked Mac before launching the candidate. No new candidate or synthetic helper was running after the attempt. No permission changes or cloud calls.
- Pending unlocked GUI pass: verify recording preflight on the exact candidate. Start only the dedicated synthetic workbench. Clear the prefill, select the current-screen example and inspect its interpreted targets. Confirm only memory actions, verifying post-action feedback and revocation on movement. Pause after a verified intermediate step, resume with a fresh token, then stop and confirm cleanup. For the ordinary window selection path use only a separately launched dedicated synthetic test window, opt into local text targeting and check the correct half, source change and disabled cloud controls. Keep the independently signed system delivery trial separate and locked.

### Per-step provider and controller diagnostics

Run `bash Scripts/run-session.sh step-feedback`. Passed on synthetic OCR regions with a mock provider. Three approvals saw verified prefixes of 0, 1 and 2. Ambiguity, eight payload mutations, cloud location, provider stop, bounded requests for another observation, cancellation, changed source, timeout and missing final evidence were covered. The app and benchmark entry points passed Swift type checking. No GUI, capture, cloud or native input was exercised.

After unlock, review the selected synthetic window task in Home, verify the second approval requires post-action evidence and test stop during review. Separately check the signed controller pair, independent AX/post preflight, foreground, occlusion and fresh ClickTarget identity. Native submission stays disabled. Before any authorized native acceptance, check that an interrupted submission displays its last confirmed milestone and forbids retry. Memory receipts do not prove physical delivery.

### Home planning session integration

- Passed `bash Scripts/run-session.sh step-feedback` with an injected M3 provider, task and generation mutations, replay after pause, insufficient budget before the first action, non-refunding resume, zero transient retries, router timeout, cancellation, wrong source and uncertain effects.
- Passed `bash Scripts/run-mock.sh test` for the shared router and the changed asynchronous `instruction`, `instruction-vision` and `window-query` entries of Scripts/run-session.sh. Offscreen Vision produced ten observations for six confirmed memory actions. Both synthetic layouts reached three verified steps each.
- Ordinary Home typechecked with refreshed Models, Flash and Session modules. This run did not open an app, capture a window, run a cloud model or deliver input. On the next authorized GUI pass, check the local request count before and after pause, rejection of the old confirmation, then stop during a pending suggestion.

### Ollama workbench path

Run `bash Scripts/run-session.sh ollama-receiver`. This test build uses a temporary high loopback port and refuses the production initializer. The Python standard-library fake receives HTTP requests from the Swift adapter. Passed two distinct 960×540 PNGs from offscreen Vision, separate Home confirmations, two verified memory steps, rejection of missing scope and stale frames, no generation for absent/remote/mismatched/expiring models, invalid output rejection, no redirect forwarding and cancellation without late approval. Ordinary Home typechecked. No real model, cloud endpoint, live window, system event or credentials were used.

Deferred live pass requires a trusted cloud-disabled local Ollama with a suitable already-resident image model and available resources. In the dedicated workbench select 按当前画面理解, expand 本机 Ollama 视觉审核, enter the exact tag and use 仅本任务使用 Ollama. Review the scope before reading observations. Confirm one memory step at a time, verify fresh feedback and stop. Never treat the earlier 27B resource warning as a successful run. A response exceeding the shared review deadline must stop the task.

### Home Flash step review

Run `Scripts/run-session.sh flash-steps` with the direct toolchain. The injected receiver exercises the actual Flash serializer and parser with distinct synthetic PNGs. Check explicit preview and ticket binding, stale preview, changed source, duplicate submission, cooldown, independent memory approvals, receipt before the next step, stopped late reply, mismatched response and nonrenewable shared slots. No real endpoint or capture is used.

Pending GUI check on the dedicated workbench only. Select a short window-label task, expand model review, choose DeepSeek, then read an observation. Verify no send on entry, toggle or freeze. Each send must show the exact filtered preview and require a separate click. Confirm the memory action separately. A receipt and a fresh frame must precede the next grant. Stop or change source to revoke. Real provider latency and usability of the one-second preview remain unmeasured.

### Selected-window read-only Home

Run `Scripts/run-session.sh window-readonly`. Offscreen generated images exercise local Vision, a three-target instruction and review invalidation after rearrangement. Synthetic metadata isolates high-confidence position change during acknowledgement, missing selection, changed epoch, stale observation, delayed/omitted frames and terminal stop. No external window or input. Live GUI still pending on a dedicated non-private test window: explicitly enable local text recognition, start capture, submit via Enter, verify coordinates, mark reviewed, move a target and verify clearance, then stop capture.

### Release candidate reuse

Build the ordinary application with `Scripts/build-app.sh release --stage`.
Before operator acceptance, run `release --stage-check`, then run `release --stage`
again. A matching build must report reuse, retain its CDHash and executable
modification time, and pass strict signature verification. Changed input returns
3 on the check command. A matching input stamp with an invalid seal must fail.
Checks never start the app or alter system permissions. Benchmark pair checks
remain independent. Live GUI and recording permission validity are not implied
by a successful code signature check.

Verified on the target Mac for this change: full staged Release compilation and
strict signature verification passed. Both stage check and repeated stage build
reused the bundle with the same CDHash and executable modification time.
Mismatched input digest returned 3. Altered signed executable content failed the
check. The candidate was restored and its original signature verified. Debug
staging and extra arguments were rejected. No app was launched.

Home task revision is covered by the selected-window regression: editing restores
the exact original instruction, rejects another task's callback, preserves the
draft when observation is unavailable, and creates a new identity after binding
again. At the next operator acceptance, verify Modify Task from read-only and
memory simulation sheets returns to Home without restarting capture or execution.

### Installed Home operator acceptance, 2026-12-31

The ordinary Release built from f4ef4a8 was installed at the fixed user
Applications location. After normal system UI renewal of its existing recording
access and the system-requested restart, the installed app captured only its
synthetic workbench at 5 FPS with local OCR at 2 Hz. Developer mode was off and
model advice remained local.

A quoted SEARCH scroll task completed 2/2 separately confirmed memory steps.
Observation 151 proposed the click, observation 153 verified the prefix before
the scroll, and the final UI showed one mark, two scrolled lines and released
keys. An earlier attempt encountered the fixture's layout change after 1/2;
the UI revoked the old approval and stopped further steps rather than replaying.
Stopping returned Home to an uncaptured state.

For the ordinary selected-window route, an independent bundle of the existing
SyntheticPattern executable provided the only target. Local text recognition
was explicitly enabled for the upper half of that synthetic window. Read-only
review matched SKY ALPHA, displayed the window identity and center at 17% from
the left and 16% from the top. The moving fixture caused a visible invalidation.
Modify Task returned the original quoted instruction to Home. Resubmission bound
a new observation, and a subsequent review showed observation 104 then 105 and
accepted the operator acknowledgement with the status reviewed, not executed.
Stop capture dismissed the review, reset local text opt-in and cleared its
observation. The selected source was explicitly cleared afterward. Home was
left idle with no source and the independent fixture was terminated.

No real user window, cloud request, Ollama load, native input or additional
permission type was involved. Native system delivery remains zero. PR53 is
unchanged. Actual Ollama and Flash per-step GUI calls, hardware global stop and
native controller posting remain outside this acceptance. No screen images or
OCR transcripts were saved. The fixture labels above are program-generated.

### Remaining native acceptance boundary

PR53 remains a locked, fixed candidate. Its source already supplies cancellation,
host-wide single-attempt and pre-COMMIT peer checks. Main now carries those guards
too. This change is source-only; no controller launch, permission request, native
event or release signing was performed.

The next native acceptance requires a separately reviewed, dedicated candidate
with native posting explicitly enabled for ClickTarget only. Ordinary release
must remain disabled. Then, during an agreed idle slot, require matching host,
fixture and controller; independent controller AX/post access; one single 2x
display; fresh unobstructed visual marker and explicit confirmation. One matched
down/up receipt and two newer blue-marker frames must verify delivery. Stop and
do not retry any uncertain submission. The existing locked candidate cannot
perform this positive test merely by renewing permissions.

Generic Home system tasks require an independently scoped production
WorkspacePort and grants for each supported tool. The dedicated mouse-only pipe
cannot be reused as that port. No authorization for new ordinary application
targets or further real tools is inferred from the ClickTarget trial.

### Home draft recovery

Run `bash Scripts/run-session.sh home-drafts` for bounded in-memory retention,
restore-to-composer only, new task identity, stale edit refusal and fresh-source
resolution. No native permission or model is required. At the next planned GUI
acceptance, submit a task, close it, restore from 最近草稿, confirm text only was
restored, edit/re-submit against a new observation, then clear the list. Do not
interpret restoration as resumed execution or a successful prior task.

### Cancelled layout worker exit

Run `bash Scripts/run-session.sh planner-drain`. A held synchronous provider
returns only when explicitly released by the test. Verify pause, stop, timeout
and target relocation revoke approval immediately, retain the busy slot until
actual exit, reject late results and keep maximum layout concurrency at one
within a review. Relocation needs another fresh observation and review after
the old worker exits. The test does not start an app, inspect a real window,
contact a model or send input. At the next planned GUI acceptance, check the
background-exit hint and disabled recovery while a slow provider drains.
