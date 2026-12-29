# Two-frame Flash integration gate

The following gates describe the original design. See the independent CLI results below. No continuous cloud session exists. Session.sourceValid feeds ObservationFlow with metadata. DesktopSession.run and Flash.send are single-use. A matched color flag cannot establish frame identity.

1. Keep cloud off by default. In a test-only coordinator pin the app-owned Synthetic window and epoch. Use a separate ObservationFlow instance so local planning cannot consume cloud work. Bind a retained image and its observation at capture by the same frame ID and capture timestamp. Never pair the latest preview with a different OCR snapshot. Use one active and one replaceable waiting slot. Drop both metadata and image together.
2. Use two distinct 960 × 540 red/blue frames in opposite orders. Preview and explicitly approve each unmasked SelectedFrame.id separately. Refresh the observation if review takes too long and require fresh approval. Enforce source, generation, sequence, frame ID and grant before dispatch and completion. Accept only ages 0–2 s from capture including encoding and response. Never transmit OCR. Expose a narrow internal FlashKit runner to the harness rather than lifting the production desktop one-shot lock.
3. Keep capture at 15 FPS and cap requests at 0.5 Hz using monotonic time. Reserve at most two attempts across the run before I/O, no retries or refunds. Each uses its own confirmedWindow grant, one Flash and ModelRouter with budget 1, output at most 48 tokens. At Rates.peak the 1024 miss + 48 output estimate is USD 0.0003648 per attempt. Stop at USD 0.0004 per request or USD 0.0008 total estimated allowance. Estimates cannot cap an actual bill. Fail closed on missing usage, errors or mismatch.
4. On stop, timeout, source loss or change, revoke first, call flow.stop(), cancel the job and release retained frames and grants. Reject late results before publication or planning. No replay on restart. Local cancellation cannot confirm provider cancellation or refund.
5. Before paid use, test two correct mock PNG requests through injected FlashTransport, mismatched IDs, over-budget third request, expiry, source change and delayed success after cancellation. Require zero post-stop publication or actions. Then measure two actual correct opposite results, tokens, latency, cancellation and worker drain separately. No system input.

Offline evidence only: compile Tests/Session/FlashPair.swift with Sources/SkyAgentSession/{SyntheticReading,ObservationFlow}.swift using swiftc -parse-as-library. The metadata probe accepted the first reply and rejected the second after stop, wrong stamp/grant, duplicates and a one-second dispatch. No image, HTTP or provider cancellation tested.

## Offline PNG transport checkpoint

Run `Scripts/run-flash.sh pair-test`. The test-only executable creates opposite 128 × 64 images in memory. Its receiver only decodes the resulting PNG data URLs and returns synthetic usage and color JSON. It uses the actual FrameBridge, SelectedFrame, ModelRouter and Flash path. The pair-test compile flag restricts the fixture to 128 × 64. Normal window checks still require 640 or 960 pixels wide at 16:9. No credential source or network transport is instantiated.

On the target Mac two correct responses were accepted, 2153 ms between receiver entries. The coordinator waits at least two seconds after completion before the next start. Wrong approval, early start and a third attempt after cooldown were denied. A transient failure made one attempt. A held response was explicitly released after stop and produced no published result. Normal Flash module type checking passed. These are local timing and simulated usage only.

At the offline checkpoint there was no live pair command.

## Independent CLI · verified with two live requests

Build and rehearse first from the repository root on the target Mac.

```sh
Scripts/run-flash.sh pair-test
Scripts/run-flash.sh pair-cli --offline
python3 Scripts/test-pair-cli.py
```

For a separately operated paid trial only, use a private interactive terminal with the compiled binary. These flags explicitly approve both generated color orders. The executable accepts no images, URLs, model names or credential arguments. Enter the credential only at the hidden prompt. Empty input stops the run. Never use a pipe, shell variable, command argument, file or chat for credentials.

```sh
./build/direct/flash/PairCLI --cloud --synthetic-pair --approve-red-blue --approve-blue-red
```

The dedicated build uses exactly two generated 128 × 64 PNGs, red/blue followed by blue/red. This supersedes the proposed captured sizes above for this CLI only. The image is generated after the hidden prompt and the second image after cooldown. Both use the same coordinator as pair-test, with Official transport in live mode and the production Flash parser. Desktop capture and single-shot CLI behavior stay separate.

One invocation reserves at most two USD 0.0004 estimated allocations, zero application retries, 48 output tokens per request and a minimum two-second wait after first success. Each reply has a two-second router deadline and must still pass the two-second observation age check. Failure ends the run. Ctrl-C terminates the CLI locally. A provider may already have processed or billed a cancelled request. The estimate uses the existing peak rate snapshot, does not enforce the provider's bill and only reports verified responses. Do not automatically rerun an interrupted trial.

Offline results on the target Mac: two opposite PNGs reached the injected receiver 2056 ms apart. Insufficient reservation, excessive reported cost, timeout with delayed success, transient failure and late response after stop all passed. CLI rehearsal verified two simulated responses with different token totals (269, 270). Missing/partial approval, extra arguments and non-TTY input stopped before dispatch. SIGINT after the first offline receipt produced no second receipt. No real requests or live credentials were used.

### Operator evidence · PR #35

The operator ran the CLI from local revision `7c6ada3` on the target Mac against the official DeepSeek endpoint. The terminal reported `PASS pair 2/2` and exit 0. Only the two generated 128 × 64 PNGs were sent. The credential was entered through the hidden interactive terminal and was neither printed nor persisted.

| Frame (left/right) | Elapsed | Prompt | Completion | Total | Cumulative peak estimate (USD) |
|---|---:|---:|---:|---:|---:|
| Red/blue | 730 ms | 271 | 12 | 283 | 0.0000957 |
| Blue/red | 454 ms | 271 | 9 | 280 | 0.0001878 |

Total usage was 563 tokens. The cost is an estimate using the rate snapshot, not an invoice. Elapsed times are per frame and exclude the inter-request wait. These were two independent HTTP requests. No desktop capture, continuous GUI session, video streaming or provider-side cancellation was exercised.

## Capture handoff · offline state checks

Run `Scripts/run-flash.sh capture-pair-test`. The app-side `CaptureViewModel.makeSyntheticPairFeed()` reads image, wall timestamp and monotonic arrival from one PreviewFrame. The feed requires running capture, the matching active helper window, 640 or 960 pixel width at 16:9, the pinned epoch and non-regressing timestamps within two seconds. It does not join an unrelated OCR snapshot. A zero change count is a placeholder, not a visual change measurement.

Only the offline test target builds the driver in `CaptureTrial.swift`. The shared review component’s observable preview, review UUID, pending state, verified count and stop state are exercised with injected snapshots. A new preview cannot replace the frozen image behind an approval. The mock receiver decodes both 640 × 360 PNGs and checks opposite color orders. Missing source before confirmation gave zero calls. Changing epoch during a held reply or stopping the trial gave zero accepted receipts and cleared preview. The shared pair coordinator checks the source before routing and before accepting a result. A separate release build passed.

No UI button, automatic upload or live camera/screen access was added. The release app exposes the feed factory internally but does not invoke this test coordinator. Real ScreenCaptureKit timing, GUI preview and approval, repeated live requests from captured frames and provider cancellation remain unverified. Before any live integration, retain separate consent for each frame and verify source identity again at transport dispatch.

## Standalone offline review component

`PairReviewPanel` and `PairReview` compile in the app target. The panel shows the full frozen preview, synthetic window ID, time, remaining validity, local attempts, accepted count and zero cloud usage. It has no online mode. The draft home presents this panel in developer mode with a local color sampler. Only the test target supplies the mock Flash transport.

The capture owner invalidates its single active review synchronously through `revokeFrame()` or when a replacement asks for a feed. Approval is tied to one frozen UUID. The panel refreshes freshness every 100 ms and checks again on confirmation and completion. Admission still uses both the monotonic and wall clocks. A newer image cannot extend the frozen frame lifetime.

`Scripts/run-flash.sh capture-pair-test` passed all three groups with injected frames. Replacement and immediate revocation produced zero sends. An over-budget response consumed one attempt without acceptance. Two verified synthetic frames produced a simulated total estimate of USD 0.000204. Mid-response revocation cleared the preview before the held reply was released. An isolated release build passed. Actual layout, live capture callbacks and remote behavior remain unverified.

## Draft home integration

The sheet is mounted in CaptureView. The app checks the upper synthetic color blocks locally through SyntheticPatternCheck, without PNG upload, OCR or model calls. This checks two separately approved frames, which may have the same color order if frozen before the pattern swaps. It does not verify the desktop cloud transport. Closing or replacing the sheet stops its review. Stopping capture also revokes the bound feed. The four-step board review remains a separate workflow.

Four injected test groups passed including the presentation model, opposite colors, stale approval and immediate clearing on dismissal or capture revocation. The 17 session groups passed. Release compilation and linking passed. No UI was launched. Pending operator checks include layout, sheet transitions, real timestamps and capture stop.
