# M3 manual original-window verification

## Verified

- Direct release app build and signature verification passed. Default CLI remained disabled.
- Three bridge groups passed. A generated 640 × 360 image round-tripped every RGB channel, including the lower half. Tests covered reversed color order, incorrect and missing grants, a vanished source, PNG identity between preview and injected transport, local label exclusion, structured summary, cancellation during preparation and upload, and late result isolation.
- Three desktop groups, three Flash groups, five mock groups and the existing local perception suite passed. M2 masking and sensitive text checks remain in place.
- With existing permission the release benchmark captured only its own SkyAgent Synthetic window at 960 × 540. It froze a frame, completed local Vision analysis, verified selection readiness, stopped and revoked. The helper exited. Initial strict edge-color checks rejected blended pixels. Interior dominance checks now validate the dedicated sample without modifying any pixels.
- No live bridge request, real work window, personal OCR upload or new permission. Earlier fixed 128 × 64 CLI and GUI trials do not validate this route.

## Scope and limitations

Original means the full output of M1 at the configured capture resolution. There is no bridge crop, masking or rescaling. The preview fits the panel. Local OCR uses normalized top-left coordinates. All visible text in the PNG goes to the provider if sent. The M2 mask affects only continuous local perception. The local OCR list is never appended to the prompt.

Cloud defaults off. One reservation per app window lifetime is shared with the built-in test. The existing USD 0.0004 estimate limit assumes 1,024 input and 48 output tokens at peak rates. This is not a billing cap. Cloud frames above 1,024,000 pixels or 4 MiB encoded remain local. The request deadline is 25 seconds after source verification. No retry. The service may charge even after cancellation. A static source can have an older latest frame. Review its time and content. General summaries are short, untrusted text. No continuous inference or control.

## Dedicated test procedure

For an isolated local check with existing permission only, run `SYNTHETIC_TEST=1 ./Scripts/build-app.sh release` then `build/Benchmark/SkyAgent.app/Contents/MacOS/SkyAgent --bridge-check`. The benchmark exits on failed permission preflight.

For operator acceptance use the normal new `build/SkyAgent.app`. Keep other inputs out of scope. Choose 专用合成采集, wait for the red and blue tiles, then 选帧预览. Verify SkyAgent Synthetic, time, full image including the lower test label, local OCR and cloud off. Stop if permission is unavailable, the source differs or the preview is missing.

Only for an authorized synthetic trial, enable the cloud switch, confirm this exact unmasked image and enter the credential directly in the secure field. Press 发送原图（计费） once. Compare the reported colors to the frozen top half, not the moving source. Record only aggregate usage, latency and pass/fail. Close and stop capture. Do not test with personal content. Cloud masking is deferred to the final extension backlog.
