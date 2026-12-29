# Visual proposal CLI

This standalone direct-build executable is disabled unless a complete mode is supplied. No image paths, arbitrary tasks, credential arguments or endpoint overrides are supported. The desktop app has no new controls.

## Offline reproduction

```sh
Scripts/run-flash.sh visual-test
Scripts/run-flash.sh visual-cli --offline
python3 Scripts/test-visual-cli.py
Scripts/run-session.sh visual-test
Scripts/run-flash.sh test
```

The mock peer decoded the generated 320 × 160 PNG. Fourteen invalid proposals were rejected, including duplicate keys, a stale ticket, out-of-range or wrong-color coordinates, changed operands and unknown actions. Source, preflight and reported budget, tool call, transient failure, timeout and replay tests passed. Subprocess checks covered disabled mode, no TTY, zero automatic actions, refusal and four simulated confirmations. Existing planning and Flash regression groups passed.

## Operator-only live acceptance

Run the compiled executable once in a private interactive terminal when authorized. Enter the credential at the hidden prompt only. Do not supply it in a command, file, chat or pipeline.

```sh
./build/direct/flash/VisualCLI --cloud --synthetic-plan
```

One generated PNG and a fixed instruction go to the existing official DeepSeek Flash endpoint. No coordinates are provided in the prompt. A random request ticket binds the reply to the local synthetic frame and board. No actual desktop, files, OCR or system events are used. The 8 s router timeout cannot cancel provider billing. No application retries. The peak estimate for 1024 input and 128 output tokens is USD 0.0004608. The local estimated allowance is USD 0.0005. Reported usage above that allowance fails validation after transmission. The provider invoice may differ. Do not automatically repeat a rejected request.

Acceptance requires exit 0, one attempt, validated usage, PASS validated proposal only, Executed=0 and board review. The closed JSON grammar requires ticket then actions in order. The click must be on the blue square (x 232–247 and y 72–87 inclusive, top-left pixels). Scroll down 3 lines at the same point, type B and Shift+Right for 100 ms are the only remaining tuples. The local adapter rechecks canonical commands before staging. Never treat a plausible explanation, unsupported field or guessed fallback as acceptance.

The optional final flag `--review` on the same invocation permits memory-only review. Enter each displayed step number separately to approve it. Anything else stops. The original frame expires ten seconds after generation, including network and review time. A second invocation in cloud mode is a separate billable request. Rehearse the review with `./build/direct/flash/VisualCLI --offline --review` instead. No live model proposal was tested during implementation.

## Live operator evidence · PR #40

The operator ran revision `cffe906` once on the target Mac. DeepSeek Flash returned the blue marker at (240, 80) on the program-generated 320 × 160 board. The validator accepted the click, scroll down three lines at that point, type B and Shift+Right for 100 ms. Exit 0, one attempt, 734 ms, 367 prompt and 57 completion tokens (424 total). The peak-rate estimate was USD 0.0001785, not an invoice.

The process reported `PASS validated proposal only. Executed=0` and `released=true`. The credential was entered at a hidden TTY without echo or persistence. No real screen or input was involved. This demonstrates one constrained suggestion for a fixed task. It does not establish arbitrary task planning, real execution or a live model-to-GUI session.

## Offline review handoff

The CLI now stages the validated provider response in the observable `ProposalReview` view model. It publishes the current memory action, review token, phase and verified receipts. A host supplies the current source and frame IDs and refreshes on changes and while draining. The CLI uses its immutable generated frame. A new observation must have a new frame UUID. Revocation calls stop immediately. Each action requires its own matching confirmation within the original ten-second frame lifetime.

Offline transport replayed the operator-reported values with fresh local IDs. Seven cases covered absent binding before dispatch, changed source, changed frame after approval, withdrawal while queued, replacement, expiry and worker rejection. All ended without verified actions or replay. The offline executable separately returned four verified memory receipts after four approvals. No live grant was reused. SwiftUI presentation and live interactive approval remain unverified.
