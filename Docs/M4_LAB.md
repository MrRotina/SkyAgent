# M4 first slice — synthetic actions only

## Scope

A separate SwiftUI application owns one 320 × 160 logical board. Only this synthetic application and the current window UUID are allowed. Point coordinates are integer values in [0,320) × [0,160). The key type is limited to space, left and right with 20–1500 ms holds. Starts must be at least 500 ms apart. Plans use the current board revision and monotonic time, expire after ten seconds and cannot be future-dated. Replacing a plan invalidates its confirmation. Clearing the board requires a distinct confirmation. There is no direct path from model output.

The audit contains action kind, outcome code and duration only. The lab has no persistent log. It generates no OS mouse or keyboard events, does not use Accessibility, and never inspects another app. Esc is local to the active lab. Losing active state requests emergency cancellation. This does not establish a system-wide emergency stop.

## Evidence

Direct optimized build and signature verification passed. Four offline groups passed:

- Hosting layout, app and window mismatch, stale revision, stale and future timestamps, invalid coordinates and durations, rate boundary.
- Double-dispatch refusal, rate limit, one-use confirmation, expiry and verified board reset.
- Simulated hold completion, cancellation, emergency stop, release and bounded audit.
- Failure after simulated key down, missing postcondition, target replacement during hold and failed release with reset blocked.

The built application was opened and exercised on the synthetic board. A mark at (210,80) produced one verified mark. Clear execution remained disabled until confirmation and then returned the count to zero. During a 1,500 ms simulated hold, Esc produced a cancelled event at 873 ms elapsed, zero completed taps, released state and a latched stop. This elapsed time includes the delay before pressing Esc. It is not a measurement of stop latency. The lab was closed.

## Remaining work

No real executor, system input, AX permission, cross-app target verification or game interaction was implemented or tested. A future system executor needs explicit authorization, independent target identity and focus checks, and a separate safety review. Prior M3 work verifies single-image requests only. Native live video and local Ollama inference remain unverified.

## Guarded execution checkpoint

Run `./Scripts/run-actions.sh guard-test` for the injected port harness. The lab build remains simulation-only and displays system execution idle. GuardStatus renders the guarded state in isolation. Only the separate probe can arm its own board.

The executor requires the immutable plan and pins the lab bundle, process ID, NSWindow number and per-view UUID. It checks trust without prompting, active first-responder focus, geometry and visibility. Logical top-left coordinates become AppKit screen-point cell centers. Point checks include the front window number and the exact hit-tested view. NativeBoard rechecks immediately before its own local state change. There is no system-wide event posting. Unrecognized targets, board clearing and unsupported geometry fail closed. Holds recheck at 25 ms intervals while scheduled and before completion. This is not a real-time guarantee.

Two injected groups passed for changed identities, focus, missing trust, movement, occlusion, negative screen origins, duplicate execution, emergency stop, cancellation and partial failure. Each interrupted hold released exactly one simulated key and committed no action. Four original groups passed again. The optimized app compiled and signature verification passed. No native view was instantiated in these tests. The injected tests do not establish native behavior. System-level input remains out of scope pending explicit approval.

## Separate native probe checkpoint

`./Scripts/run-actions.sh probe-build` only builds and verifies `build/SkyAgentActionProbe.app`. Its exclusive bundle is com.skyagent.actionprobe. The normal simulation app is not an accepted target. The probe binds its own process, window number and view UUID. It uses a read-only Accessibility trust gate without prompting. No screen recording or Input Monitoring is required. The board changes only local AppKit state. No global mouse, keyboard or AX actions are implemented.

Build and signature checks passed. The injected probe session passed missing trust, idle, arm without dispatch, wrong confirmation, one-shot success, replay rejection and emergency release. The two guard groups passed. These tests require no live permissions.

After separate explicit approval only, use the probe alone. Verify locked status if untrusted. Only an authorized operator may grant Accessibility to this exact build. With focus on the board, prepare a center mark, check armed state and confirm once within 10 seconds. Verify one mark and idle. Prepare and confirm the hold, press Esc during it and verify released state with no completed tap. Restart the probe for a focus-loss check. Stop on any unexpected target, focus or permission condition. Native event delivery to other apps is outside this checkpoint.

## Operator acceptance on the target Mac

The rebuilt probe initially showed locked status. The operator authorized renewal of Accessibility for this probe alone. A single deferred activation request after launch brought the board into focus. The activation button can request focus again while idle. No repeating focus requests are scheduled.

- The focused board armed a center mark at (160, 80). One confirmation produced one mark, returned to idle and disabled confirmation.
- After a connection interruption the same board showed lost focus, latched stop, released key, one mark and zero completed holds. The exact interruption timing was unknown.
- In a fresh probe the 1200 ms simulated Space hold reached active. Esc during the hold produced manual stop, cancelled status, released key, zero completed holds and disabled confirmation. The probe then exited.

All effects stayed inside the AppKit board. Occlusion and precisely timed focus loss during a hold were tested by injection only. No cross-application control, OS input delivery or global emergency shortcut was verified.

## Main window integration

Build with `./Scripts/build-app.sh release`. Open SkyAgent and select 动作试验. No capture, model, file or network input is involved. The blank board starts in simulation. The only desktop plan is a center click at (160, 80). Prepare within the first 20 seconds, then confirm within 10 seconds. The 30-second session stops on Esc, closing or resigning key. A new window resets simulation only. No global shortcut or keyboard posting is installed.

The native option defaults off. Only the app's own board accepts the in-process event pair. It checks its original window object, content view, bundle, PID, window number, instance, focus, geometry and hit ownership. This path needs no Accessibility permission. The separate probe retains its own trust check. Native preparation consumes the only allowance for this process even if cancelled. The window dispatches a synchronous AppKit down/up pair and requires both acknowledgements from that board. Local press state clears on exit. Esc revokes pending plans but cannot interrupt synchronous delivery already in progress.

Release build and signature checks passed. Simulation reached armed and verified, disabled replay and left one native allowance. Esc while armed disabled both preparation and confirmation. Four action groups and four guard groups passed, including injected deadline, identity, trust, quota, cancellation, occlusion and replay checks.

In the release UI, an expired board was locked with one allowance remaining. After opt-in, one confirmed native center click produced one blue mark, zero Space completions and verified status. Preparation and confirmation were disabled. Reopening returned to simulation with zero native allowance and a disabled native option. The main window remained uncaptured. No permissions changed. This verifies only local AppKit dispatch. Cross-process input and global stop remain unverified.

### Probe image coordinates

`Scripts/run-actions.sh guard-test` passed with an injected probe surface. ProbeMapping converts the center of a top-left image pixel to AppKit screen points using the exact content rectangle. Callers must exclude padding and rotate the revision on every geometry or focus transition, even if later restored. The synthetic checks cover negative screen origin, 640 × 320 pixels over 320 × 160 and 480 × 240 point content, boundary violations, movement, resizing, focus loss, changed resolution, identity, trust and stale revision. No OS events were sent. This isolated conversion has no input authority. Live revision tracking and physical display calibration remain unverified.

### Live geometry follow-up

The guarded probe now checks ProbeMapping against its existing fixed 320 × 160 logical action grid and requires agreement with the original point calculation. A new AppKit revision invalidates an armed snapshot even when the rectangle returns to its original value. The executor rechecks the ten-second observation limit before start. No new input destination or permission is enabled.

`Scripts/run-actions.sh calibration` created two short-lived AppKit windows, rendered the board into its own bitmap and compared pixel-center mappings against the inverse AppKit backing conversion. On the single attached 2× display the maximum error was 0 pixels at the center and four corners of both 640 × 320 and 576 × 288 bitmaps. Moving and restoring the window, resizing and restoring, first responder and key-window transitions changed the revision. Covering the center with the second window denied ownership. Ownership returned after uncovering. The board ended with no marks or held keys. No screen capture or input dispatch occurred.

`Scripts/run-actions.sh guard-test` independently passed injected stale revision, expiry after arming, cancellation and geometry changes during a simulated hold with one release. The native probe compiled separately without replacing its installed bundle. These checks do not establish a live authorized action, capture-to-window alignment, physical shortcut delivery, or mixed-scale and multi-display calibration. Temporary occlusion is checked at the point of use. Full occlusion history is not guaranteed.

### Single-display ScreenCaptureKit alignment

Run from the repository root with existing SkyAgent recording access. The instrumented build stays under build/Benchmark. It exits before launching the child if preflight fails.

```sh
SYNTHETIC_TEST=1 Scripts/build-app.sh debug
build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent --alignment
```

The benchmark binds the launched child PID and exact borderless window number through MacScreenCapture. The child reports AppKit content geometry and whether it owns the center. Five green squares and a phase-specific red square are measured in memory. The test maps the centers of matching pixels with ProbeMapping.pixelCenter, averages each marker and compares it with the expected host position. The maximum absolute axis difference is converted back to capture pixels. A pass requires at least 100 matching pixels per marker and at most one capture pixel error per axis. During development an absolute red-channel cutoff discarded much of the green fill. The final detector checks green dominance.

One 2× display, 640 × 360 output at a 15 FPS target, six markers per phase. Each settled phase used a fresh window-only stream.

| Stage | Content in points | Maximum axis error in capture pixels |
| --- | --- | --- |
| Initial | 640 × 360 | 0.048 |
| Moved 30 points right and 20 up | 640 × 360 | 0.059 |
| Resized | 800 × 450 | 0.971 |
| Center covered by second synthetic window | 800 × 450 | 0.971 |
| Uncovered | 800 × 450 | 0.971 |

The window-only image retained the covered marker. The child independently confirmed the overlay owned the center and the test rejected that placement. Previous phase identities, a retained frame after 2.1 seconds and inactive placements were rejected. After every stop the mailbox was empty and counts stayed unchanged for 150 ms. The helper exited. No frames were saved or sent, and no input was dispatched.

These are benchmark checks using real frames and a test-only placement gate. The largest observed error corresponds to about 1.21 host points. This does not certify sub-point targeting, continuous movement during a single stream, arbitrary window decorations, mixed displays, or actual input. ScreenCaptureKit image visibility alone cannot establish target ownership.

### One visual click inside a dedicated AppKit fixture

The instrumented SkyAgent build starts its own ClickTarget child. An inherited pipe reports the random generation ID, window number and origin. The initial marker position is never disclosed over that pipe. SkyAgent binds the exact child PID and window number with ScreenCaptureKit. It scans the 640 × 360 frame for a bounded red cluster and maps pixel centers into AppKit coordinates with ProbeMapping. Only the dedicated test build includes this entry.

With existing recording access, build using `SYNTHETIC_TEST=1 Scripts/build-app.sh debug`. The following four commands are negative checks. Each creates a separate random fixture.

```sh
app=build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent
"$app" --visual-click cover
"$app" --visual-click blur
"$app" --visual-click expired
"$app" --visual-click stop
```

All four returned matching DENIED receipts with zero down and zero up. They exercised a second synthetic window covering the marker, first-responder loss, a frame held for 1.1 seconds against a one-second age limit, and explicit invalidation. Negative modes cannot dispatch. They verify the same validity predicate rejects each fault. The parent also checked a wrong generation and rejected permit reuse after consuming it. The child accepts a single command per launch.

The separate operator command `"$app" --visual-click --confirm-once` ran once on a 2× display at code checkpoint 3642f95. The target checked generation, window identity, parent, foreground, first responder, unchanged geometry, visibility, top window and hit-tested view. Before each event it required a fresh frame and a location within one point per axis of its private marker center. The target dispatched one synchronous NSEvent down/up pair with NSWindow.sendEvent to its own view. It returned MARK with one down and one up. A later ScreenCaptureKit frame independently showed a blue cluster within one point per axis of the red centroid. Capture stopped with an empty mailbox and unchanged count after 150 ms. The helper exited and no ClickTarget remained.

This establishes a real local AppKit event round trip using a cooperative test target. It does not test system pointer movement, OS-level cross-application delivery, global emergency routing or control of ordinary apps. No Input Monitoring, AX action, private window, saved image or cloud provider was used. The one-shot permission is per launch. Do not retry automatically after ambiguous delivery.

## Typed offline actions

The lab plan retains its existing point mark as the simulated click. Three additional actions require a separate confirmation bound to the current plan UUID. They use the same synthetic window, revision, age and start-rate limits.

- Scroll at a valid board point by one to eight lines in either direction. Verify the point and cumulative offset.
- Replace the mock field with 1–48 printable ASCII or basic CJK scalars, at most 128 UTF-8 bytes. Reject blank input, line breaks, tabs and directional controls. Only synthetic text is used. The latest value lives in board memory until replaced, cleared or discarded. The audit omits it.
- Simulate Shift with Left or Right for 20–500 ms. Verify the completed chord and released state. A stuck chord blocks reset.

Run `Scripts/run-actions.sh test` and `Scripts/run-actions.sh guard-test`. Tests cover parameter rejection, wrong targets, stale observations, one-use confirmation, feedback, cancellation, failed release and no automatic replay. Native mapping and commit reject these new cases. No GUI commands, model output, clipboard or system events are connected to them. The session board still permits only a center mark.

## Reviewed memory task in the offline console

Run `Scripts/run-session.sh interactive` and enter `board`. This separate task uses a private 320 × 160 mock board. Its four typed steps mark the center, scroll two lines there, replace the synthetic field with the fixed sample “Sample A” and simulate Shift+Right for 250 ms. No user text, capture, model, native executor or system input enters this path.

1. Read the current step and its UUID. Enter `confirm <UUID>`, then `next <UUID>` with that same value. Bare confirmation and previous or foreign step identifiers are refused.
2. Use `status` or `history` to collect verified progress and the next review. Wait at least 500 ms between starts. Each proposal expires after ten seconds. A failed attempt consumes its approval. No automatic retries occur.
3. Before the first dispatch, `board reverse` replaces the order and invalidates the old approval. After dispatch no replacement is allowed. For this task, `pause`, `disconnect` and `stop` abort the sequence. Use `clear` after the worker drains, then `connect` if disconnected. Starting another task requires fresh approval. Clear drops the plan and receipts, retaining the same in-memory mock surface and rate limit until process exit. Use `quit` to exit.

The original center-only session remains separate. The new sequence validates synthetic target identity and board revisions only. Live frame provenance, graphical review and cross-process delivery are outside this check.

## Reviewed visual proposals · memory only

Run `Scripts/run-session.sh visual-test` for deterministic checks. The interactive console accepts `visual blue 3 B`. The grammar is `visual <red|blue> <1–8> <A|B>`. It means click the specified marker, scroll down that many lines there, insert that synthetic letter and simulate Shift+Right. The console shows the proposed step before each token-bound confirmation. Use `confirm <UUID>` then `next <UUID>`, followed by `history`. Each step has its own UUID. The original observation has a ten-second lifetime across the whole sequence. Starts are at least 500 ms apart. Use `clear` after interruption, then request a fresh plan. No automatic continuation.

VisualPlanProvider is independent of the existing description API. Only mock providers are admitted. RasterPlanner computes the centroid from a 320 × 160 indexed synthetic image. Commands are decoded from at most 1024 bytes of canonical sorted-key JSON. The memory-v1 envelope binds the ticket, board source UUID and frame UUID. Exact round-trip encoding excludes extra or duplicate fields and noncanonical representations. The adapter checks the ordered four-action grammar, pixel bounds and color, matching scroll target, requested sample and line count, and a 20–500 ms Shift+Right duration. No raw command text reaches an executor. A changed or expired observation is checked before approval, dispatch, during holds and before commit. Only the existing memory board receives validated values.

The same blue instruction produced x=239 and x=79 on mirrored fixtures. The CLI test harness supplied separate simulated operator confirmations and verified four receipts and released state. Tests cover unknown commands, malformed fields, scope mismatch, withdrawal and stale approvals. This is a limited synthetic task grammar and deterministic mock, with no general language planning, live provider, screen, system input or network.

### Home execution and ClickTarget integration — development branch

The normal Home path keeps its memory board. ReviewedDispatch binds a single reviewed click, scroll, sample input or timed chord to a source generation and observation. It checks board identity, revision, exact action, age and release. The board ACK advances only to awaitingObservation. A later matching observation is required before the workspace can advance. This proves an internal effect and continued target presence only.

The benchmark host can hand a previously prepared PR 30 fixture to CaptureViewModel.start(attached:). The host must supply the private child pipes, exact READY record, trusted build pins and the controller's own recent preflight. The receiver checks the selected source against the child PID and window, the benchmark bundle location, code requirements, an independent AX/post receipt tied to the controller hash (15 seconds), single 2× screen, frontmost owner, geometry, visibility, freshness and marker stability. The fixture must have been launched for zero-event simulation. The only accepted pipe command is simulate. A matching SIMULATED 0 0 receipt cannot count as a native click. The regular app does not construct an attachment. There is no automatic discovery, preflight launch or native send switch.

ClickTargetProofGate separates a tagged local-window or native MARK 1 1 receipt from the subsequent visual check. Native proof requires two distinct increasing post-ACK frames from the same generation with the blue centroid within one point. Mixed red/blue pixels invalidate the marker. A repeated frame or reversal after the first blue invalidates the proof. The signed fixture heartbeat provides new frames without another event. Only the existing local AppKit harness uses the marked path in this branch. Its synchronous draw may precede its ACK, so it requires capture after submission. Never treat either a memory receipt or a simulated controller response as native evidence.

Remaining acceptance in one batch
- Verify all four reviewed memory actions, missing or duplicate ACKs, stale observations, target movement, interruption and release. Require a new token after an eligible pre-submit replan. Never replay a submitted action with an uncertain outcome.
- With a separately prepared signed benchmark pair, exercise the private handoff and zero-event reply. Check pin mismatch, stale trust, wrong source, overlay, focus loss, timeout, cancellation and helper exit. A foreground-changing confirmation must fail closed. Confirm whether a non-activating operator control is needed before enabling the handoff for operators.
- Actual controller launch integration, system posting, native post-ACK frame timing and cross-process release are still unverified. No system route is enabled in Home.

### Paired Home candidate (development only)

The benchmark host now owns the fixture launch and the independent controller preflight. For the deferred acceptance pass use one clean checkout and the same artifact throughout.

```sh
SYNTHETIC_TEST=1 PAIRED_HOME=1 bash Scripts/build-app.sh release
bash Scripts/build-pid-mouse.sh --verify-only
open -n build/Benchmark/SkyAgent.app --args --controller-home
```

The build pins the fixture and controller before sealing the host. Rebuild the complete set together. Local ad hoc signatures do not guarantee retained macOS permission. A successful static check does not prove runtime trust. Normal Home has no such launch path. The paired path uses preflight only and keeps native posting locked in ClickTargetPolicy. No launch flag unlocks it.

A nonactivating operator panel leaves the dedicated target in focus. Only one approved point is eligible. The fixture must echo the generation and approval with ARMED before the host rechecks and commits. Stop closes the channel. An uncertain commit forbids retry. SIMULATED requires zero events. Future native acceptance requires independent AX and post access, one matching down/up receipt and a newer captured blue marker at the same point within one host point. A neutral corner refresh keeps static frames changing independently of the marker. No scroll, typing or chord is delegated to this target. SyntheticPattern consent is never reused.

### Single-click candidate handoff revision

Build host, fixture and controller together for the deferred pass. The fixture verifies the running host against its sealed bundle and checks the launched controller against the embedded hash. The controller now requires separate PREPARE and COMMIT messages for one matching generation, approval, target, point, time and event token. The fixture rejects host EOF or extra data before forwarding commit. Both replies echo the generation and approval. After commit, cancellation cannot recall a posted event. Missing receipt or missing post-receipt vision means unknown delivery and forbids replay.

The host button for one native click is compiled behind the shared false policy. A separate reviewed source change and rebuild are required for native acceptance. No preference or runtime flag grants this. Local ad hoc signature checks establish consistency of this pair only. Verify real signatures, identity, existing screen capture access and independent controller AX and post permission on the exact build. Confirm focus, the 1-second frame deadline, unobstructed point, one display at 2×, cancellation and zero delivery before any separately enabled native attempt. No new permission is implied.

### Keeping an approved controller stable

Use one isolated checkout at a fixed location for the paired benchmark. Before a rebuild, run `bash Scripts/build-app.sh release --check-pair`. Exit 0 means the signed pair is eligible for reuse. Exit 3 means inputs changed or the sealed input stamp is absent. Stop on signature errors. The first build after upgrading from an unstamped host regenerates both parts. Later host-only changes can reuse the signed fixture and controller. The host itself is signed again and may require its own recording approval.

The stamp covers the build mode, paths, compiler and SDK versions, controller and fixture sources, posting policy and build scripts. The existing host seal and both binary pins must also validate. This is local build reuse, never a cached permission decision or proof of developer identity.

For an existing pair, run `bash Scripts/build-pid-mouse.sh --preflight-only` from that checkout. It checks pairing before and after independent LaunchServices startup. Exit 0 requires the exact positive AX and event-posting result. Exit 3 indicates missing access, 4 a launch failure and 5 an invalid receipt. Other failures are blocking. Do not substitute a directly executed binary. This command neither requests access nor starts capture or event delivery. Native posting stays disabled regardless of the output.

### Locked single-attempt review after PR 52

The ordinary release and the paired benchmark are distinct artifacts. Only the benchmark built with both switches above includes the controller Home route and embedded pins. Both hosts identify as com.skyagent.local. Only the exact host being tested needs Screen Recording. The sibling com.skyagent.presscontroller independently requires AXIsProcessTrusted and CGPreflightPostEventAccess. A host capture grant, a matching bundle ID or an old AXPress grant proves neither. No Input Monitoring is requested.

The current release failed capture preflight. The earlier sealed benchmark pair passed signature and pin checks but the independent controller returned AX false and post false. Recording access for that benchmark host was not established. Zero system deliveries. These ad hoc signatures check local consistency, not publisher identity. Before any enablement review the exact build provenance, executable hashes and sealed parent chain. Never assume an arbitrary ad hoc rebuild with the same identifiers is trusted.

This review branch retains the shared source lock across host, fixture and controller. A successful independent preflight reserves at most one native preparation per host process, before launching the fixture. Another host object cannot replenish it. Only the identical child Process may consume the reservation before CONFIRM. Cancellation, launch failure after reservation and uncertain delivery do not restore it. After CONFIRM the fixture rechecks the live parent and pinned controller, then checks pipe cancellation, focus and geometry immediately before COMMIT. A stop after that boundary cannot retract events already submitted. Reconcile manually and do not replay, even after restart. Type checking passed for the fixture, action module and benchmark app. Runtime behavior of this change remains unverified.

For one future acceptance pass, first complete a separate native policy and trust review. Freeze one final paired build before any permission work. Use --verify-host and --preflight-only with Scripts/build-pid-mouse.sh on that exact pair and verify capture preflight in its own host. Stop on any failure. Any required macOS authentication belongs to the operator. On one unobstructed 2× primary display, check the zero-event simulation first. Only under an independently reviewed native build and valid permission, approve one fresh dedicated marker in controller Home. Require matching generation and approval, one MARK 1 1, two subsequent blue frames, stop and verify child exit. A SUBMITTED response alone never proves delivery. Never use a production task or other window for this pass.

### Frozen locked pair and independent preflight P1

Code checkpoint 1be825f. The isolated paired Release build, strict signature and embedded pin checks, and reuse eligibility passed. The only controller-related executable run for testing was the Foundation-only parser check. No controller or host launch, live permission check, screen capture or input occurred. Older preflight results are not evidence for the new pair. This build remains simulation-only even if both permissions pass.

The controller now obtains its own running code identity via Security.framework and returns the signed code digest, one fresh request UUID and two independent permission bits. The host checks the exact record against its own embedded digest, ticket and six-second monotonic launch deadline. The CLI verifier also checks the preflight ticket and unchanged pair. An exit code alone is never permission. The ticket correlates replies, not proof of publisher identity. The launch result is only a prerequisite. Live trust at commit is still mandatory. Capture access is checked again on approval and before CONFIRM. The controller is not permitted to request additional privileges.

Reproduce the new offline checks without launching either app:

```sh
mkdir -p build/review-p1
xcrun swiftc -parse-as-library Sources/ActionLab/ClickTargetPreflight.swift Sources/ActionLab/ClickTargetPolicy.swift Tests/PIDMouse/PreflightChecks.swift -o build/review-p1/check
build/review-p1/check
```

Passed all four trust combinations, mismatched digest and ticket, obsolete, incomplete or extra bytes, invalid elapsed times, failed launcher and locked default. At operator time use the frozen pair in its original isolated checkout. Check --verify-host, then --preflight-only. If the independent result is negative or the paired host lacks capture permission, stop. Only the exact paired SkyAgent.app needs screen recording and only SkyAgentPressController.app needs Accessibility and effective post access. Do not grant either permission to the fixture, shell or a different build. The simulation must produce SIMULATED 0 0 and clean shutdown. A future native build would need a separate review and new identity checks.
