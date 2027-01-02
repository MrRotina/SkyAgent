# Changelog

## Home planner cancellation reliability

- Retain a cancelled synchronous layout worker until its actual exit. Pause/recovery/relocation cannot overlap replacement work; old results remain revoked.
- Show the draining reason independently of the stopped task status. No permission or native-input change.

## Home draft recovery

- Keep five bounded recent user-authored task drafts in memory; restore only to an empty composer and clear explicitly.
- Preserve original instructions for the existing workspace edit action; restore never retains source bindings, providers or approvals.

## M5 offline tasks (partial)

- Added a local synthetic workbench with live Vision, per-step memory receipts, target-change cancellation and explicit recovery. The separate system controller remains locked.

- Put offline task entry on the home screen. Group lab shortcuts and diagnostics under 开发者模式 while retaining explicit plan review and stop controls.

- Connect the dedicated synthetic change detector to reviewed mock plans. Add an optional one-use verified synthetic color match gate verified in the release GUI.

- Route a fixed observation through the offline model before reviewing a typed task plan. Reject stale, malformed or expanded plans.

- Show checked synthetic values, thresholds and signed differences with current-session totals.

- Added text goals, explicit review after failure and a single verified mark on a synthetic memory board.

- Added opt-in local progress snapshots, manual restore with fresh confirmation and separate deletion.

- Added desktop and CLI plan review, simulated interruptions, manual recovery and bounded verified history. Updated the Swift 5.7 manifest to share the session and action libraries with the app.

## M4 — desktop board (local AppKit verified)

- Added a guarded one-plan synthetic window to SkyAgent with local Esc, deadlines and a disabled-by-default native path.

## M4 — first simulation slice
- Added a separate synthetic board with typed plans, single-use confirmation, cancellation, emergency latch, simulated key release, outcome verification and bounded audit metadata. No OS input.

## M3 — selected-window preview
- Added manual original-resolution window selection, local OCR and a separate single-frame DeepSeek grant. No automatic sampling or display fallback. Verified a dedicated synthetic window end to end. Fixed collapsed preview and helper shutdown order.

## M3 — desktop model panel preview
- Shared FlashKit between the CLI and app. Added offline simulation, a default-off synthetic image test, temporary secure input, cancellation, usage and estimated cost. Release GUI passed one synthetic trial and grant reset checks.

## M3 — DeepSeek Flash CLI
- Added an isolated, opt-in synthetic image CLI with hidden terminal input, usage estimates, strict fixture checks and offline tests. One live synthetic CLI trial passed.

## M3 — offline simulation only
- Added an isolated provider contract, synthetic fixtures, strict response checks and a CLI with cancellation, timeouts, bounded retries and simulated budgets. Live adapters remain out of scope.

## M2 — local perception, verified on synthetic windows
- Opt-in Vision OCR, normalized observations, masked tile changes, bounded independent sampling and read-only AX adapter.
- Added synthetic privacy, cancellation, performance and regression checks.

## M1 — verified local preview
- Explicit window/display selection, FPS and width settings, isolated switching and recoverable errors.
- Split conversion failures and mailbox overwrites, rolling frame-to-preview quantiles and cleanup diagnostics.
- Added synthetic window benchmark and slow-consumer, isolation and percentile tests.

## 0.1.0 — M0, 2026-12-28
- Native SwiftUI and ScreenCaptureKit primary-display capture with local-only preview, session isolation, stop and retry, real frame metrics and bounded mailbox.
- Toolchain-compatible direct ARM64 app build, ad hoc local signature, five shared automated checks.
- Verified 10+ minutes live, stop and 30-second stability, five restart cycles, close during capture and reopen. See Docs/M0_VERIFICATION.md for measured results and limits.
- Research recorded for open real-time desktop architectures and public streaming providers; no provider traffic or action control yet.

### Home workbench (draft)

- Connect continuous label observations to reviewed memory-board actions and per-step feedback. Allow one target relocation before the first step, with fresh approval.
- Invalidate stale preview approvals on capture loss and isolate the local workbench from marker and model review.
