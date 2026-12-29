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

### Draft PID mouse preflight

Build with `SYNTHETIC_TEST=1 Scripts/build-app.sh debug` and run `build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent --visual-click inspect`. This is a zero-delivery diagnostic. It launches only a test child in check-only mode. That mode rejects any command other than inspection before the event path. It does not run the earlier AppKit positive test.

On one 2× display, a real ScreenCaptureKit frame supplied the red centroid. Two pipe round trips verified the generation, window, age, focus, stable geometry, private marker center, hit view and point ownership. The parent independently checked the child process, source ID and frontmost process. Both target replies reported zero down and zero up. After stop the mailbox cleared and the frame count stayed frozen.

The controller trust and signed-target flags deliberately remain false in the real diagnostic. Tests injected both values to exercise the guard. At each of two checkpoints the test rejected 12 altered fields. It also rejected expiry without a changed snapshot, failed-ticket reuse and successful-ticket reuse. The positive simulation converted AppKit to Quartz coordinates and created two in-memory CGEvent objects, then discarded them. No events were posted. No target color change is claimed.

The existing dedicated controller is ad hoc signed and lacks a CGEvent posting path. The prior button fixture ignores mouse down and accepts AXPress only. No TCC inspection, permission prompt or controller replacement occurred. Another process cannot establish the controller's current posting permission. Before any live trial, require a reviewed controller build with its own nonprompting permission check, explicit scope for a single PID-directed mouse pair, signed target binding and one-shot confirmation. Require target receipt and independent blue-frame verification before acceptance. No global posting fallback or retry on ambiguous delivery.

### Draft dedicated PID delivery entry

The prior AXPress app remains in place. Build the separate test variant in order with `SYNTHETIC_TEST=1 Scripts/build-app.sh debug` and `Scripts/build-pid-mouse.sh`. Rebuild the controller after changing the target because its code signature hash is pinned. The dedicated controller is under build/Benchmark/SkyAgentPressController.app. It has the same bundle identifier as the dedicated controller but a different ad hoc signature. The main app does not post events.

Use `build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent --visual-click` with one of these arguments.

- `inspect` exercises 12 injected faults at both checkpoints and checks target zero-event replies.
- `simulate` launches the dedicated controller from its signed fixture parent. The two-round handshake passed, the mock sink observed one down/up pair and refused reuse, and the target acknowledged zero actual events. Capture stopped and the target exited.
- `--pid-preflight` runs the controller via Launch Services before any target launch. AXIsProcessTrusted and CGPreflightPostEventAccess are read-only. Missing, malformed or late results fail closed. Direct shell execution reported both flags true, while standalone app execution reported both false. The integrated preflight exited 3. The standalone result governs. No settings changes or permission requests were made.
- `--pid-confirm-once` is reserved for a separately verified authorized test. It was not run. The live controller must also pass both checks in its own process. Only the verified direct parent can receive the pair, with no PID argument, global fallback or retry. Both processes recheck the generation, placement and ownership. The target matches the sender PID and a per-attempt event tag and the capture side requires the blue marker after the matching receipt. Submission alone would not establish delivery.

No real CGEvent was posted. Keep the branch in draft until the dedicated standalone identity passes and the one-shot receipt and independent color change are verified. Prior AXPress consent and a matching bundle identifier alone do not establish this capability.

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

### PID controller identity and daytime checklist · draft

The existing AXPress app in `build/SkyAgentPressController.app` and the PID variant in `build/Benchmark/SkyAgentPressController.app` both verified with bundle ID `com.skyagent.presscontroller`. Both have ad hoc signatures, no team, and distinct designated requirements tied to their own CDHashes. The PID build embeds the exact ClickTarget CDHash, so even a fixture-only change can change the controller identity. A matching name or ID does not prove continuity of authorization. The changed path, code identity and shell attribution are plausible factors. The exact OS decision was not determined.

**Current build.** Keep the verified pair in its existing Benchmark paths. Run `Scripts/build-pid-mouse.sh --verify-only` before reuse. This checks strict signatures, identifiers, executable and the embedded target hash literal without launching or signing. The literal check is a packaging diagnostic. The live SecCode parent check is still required. Unknown flags fail closed. Do not run the no-argument rebuild for permission diagnosis.

**Release proposal, not applied.** Use one reviewed controller per stable ID and one fixed install path. Avoid shipping two different helpers sharing the same ID. Keep AXPress separate during development. For a future authorized distribution build, sign the final target first, pin its exact hash, then sign the controller with a consistent Developer ID Application identity and team under the standard signing requirements. Check the previous and new designated requirements for compatibility and verify each strict signature before replacing any installation. A separately identified variant needs its own initial authorization. Never relax the target pin or copy grants. Stable signed identity can reduce repeated approvals, with no guarantee of TCC retention. No certificate, Keychain or system setting changes were made.

**Daytime acceptance on an unlocked Mac.** Use only the already approved dedicated synthetic fixture.

1. Run the static check above. On failure stop and review the build pair.
2. Run `build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent --visual-click --pid-preflight` once. Require independent AX and post success. On denial or ambiguity stop before capture. No shell substitution or permission retry.
3. Only with existing capture access and all guards passing, run the same command with `--pid-confirm-once` instead of `--pid-preflight` once. Require a matching one-down/one-up receipt, independent blue-frame verification, capture stop and child exit. Any uncertain delivery remains unverified. Never auto-retry.
