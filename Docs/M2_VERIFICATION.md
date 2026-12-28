# M2 local perception verification

Direct arm64 release builds and ad hoc signature checks passed. Core 9/9 passed. Synthetic image checks passed for repeated Vision recognition, normalized coordinates, confidence, masking, sensitive strings, static and changed content, mocked AX denial and PID isolation. A blocked test reader allowed 1,000 offers in 0.19 ms with 999 replacements. Cancellation, old-result isolation, timestamps and sampling checks passed.

## Instrumented application
A dedicated moving 960 × 540 window had a fixed SKY ALPHA label at upper left and SECRET at lower right. The lower half was masked. Capture target 30 FPS, OCR cap 5 Hz. Over approximately 21.33 s after preview startup, counters reached 629 frames (~29.49 FPS), 103 completed observations (~4.83/s), one pending replacement and zero analysis failures. The test saw 79 matching samples, detected movement and found no masked label in sampled output. Switching to a second generated window and stopping cleared observations.

Callback-to-observation P50/P95 98.6/101.6 ms across fresh results sampled by the UI at roughly 250 ms intervals. Rolling preview P95 34.3 ms. CPU 86.5% on a single-core scale for the app process. Two-second ps RSS samples during steady capture were about 178–192 MiB, reaching 202 MiB around switching. Approximate counters include startup frames and UI polling lag. This short run does not assess long-term leaks.

## Limits
Ordinary release launched idle with OCR off and lower mask selected. Initial refresh reported missing screen recording permission. On recheck the existing grant worked without a settings change by the tester. No real AX reads, display capture, network audit or model calls. The AX adapter is standalone. Heuristics may miss split or mistranscribed sensitive text outside masks. No frames or recognized output retained on disk.

## Ordinary release UI
Selected only the dedicated synthetic window. At 960 × 540 and 15 FPS with 5 Hz OCR, masking the lower half yielded one text region and eight changed tiles at the sampled point. After stopping and masking the upper half, the sensitive test label was in the unmasked half. The UI showed zero text regions and eight changed tiles. Both samples showed 5.0 OCR FPS with no failures or replacements. These observations complement the explicit synthetic string assertions. Stop cleared preview and perception after 99 and 118 frames respectively. The generator exited and the app remained idle with OCR off and the lower mask restored.
