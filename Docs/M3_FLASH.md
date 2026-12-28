# M3 DeepSeek Flash verification

## Evidence and scope

The independent service smoke test reported HTTP 200, left red and right blue, stop, 904 ms, 256 prompt misses and 12 completion tokens on 2026-12-29 (UTC+8). It did not exercise this adapter. The separate SkyAgent CLI trial passed on 2026-12-29 at approximately 02:59 UTC+8. The operator reported one attempt, exit 0, left red and right blue, 778 ms, 259 prompt tokens (zero hits), 9 completion tokens and 268 total. Peak estimate USD 0.0000885. An earlier empty credential prompt stopped before sending. The live trial used hidden input and the reviewed 5d36c1a build. This CLI trial covered no desktop UI, private images, real OCR, streaming video or action control. See M3_DESKTOP.md for the separate panel.

The direct Swift build passed. No arguments leave the CLI disabled. Explicit flags without a terminal stopped before sending. Three injected test groups passed for endpoint and redirect rejection, body and header separation, synthetic image and observation, grants, budget, accounting, unexpected fields and duplicates in the answer, incorrect colors, status mapping, cancellation, timeout and retry suppression. Five offline model groups and nine core checks passed. Redirect checks invoke the delegate with a suspended task and do not contact a server.

A pseudoterminal probe supplied a random marker to a non-sending executable. It found no echo or files in the isolated working directory. The CLI does not read credentials from arguments, environment variables, chat or Keychain. Its input buffer is cleared. Swift and URLSession may retain in-memory copies until process exit. No OS-wide forensic persistence audit was performed.

## Authorized synthetic trial procedure

From the repository root run `./Scripts/run-flash.sh` to build disabled. In a trusted interactive terminal run `./build/direct/flash/CLI --cloud --synthetic-image` only once after approval. Type the credential at the hidden prompt. Empty input aborts. Never paste credentials into chat or a shell command. No automatic retries. A timeout or cancellation after sending can still incur a charge.

The only destination is https://api.deepseek.com/chat/completions with model deepseek-flash. One 128 × 64 generated red/blue PNG, a fixed instruction, disabled thinking, JSON object mode, no streaming, 48 output tokens maximum. Transport deadline 20 seconds and router deadline 25 seconds after input. Record the exit status, exact match, elapsed milliseconds, token counts and estimate only. Require one attempt, finish reason stop, consistent usage and correct colors. Confidence here is a deterministic fixture score of 0 or 1. Do not infer general visual accuracy from one result.

## Estimated USD, not a bill

[Pricing snapshot](https://api-docs.deepseek.com/quick_start/pricing/) for deepseek-flash, V4.1 Flash 1214, 2026-12-29. Configurable Rates values per million tokens for cache hit, cache miss and output are 0.006 / 0.30 / 1.20 peak and 0.003 / 0.15 / 0.60 off-peak. CLI uses peak rates conservatively. Absent cache details count as misses. The independent 256 + 12 example costs an estimated 0.0000456 off-peak or 0.0000912 peak.

Preflight estimates 1,024 uncached input plus 48 output tokens at USD 0.0003648 against a USD 0.0004 session estimate limit. Input count is a planning assumption. The service determines actual token usage. A post-response budget failure cannot reverse a charge. This is not a provider-side spending cap. Recheck prices before paid use.

[Vision](https://api-docs.deepseek.com/guides/vision/) · [Thinking mode](https://api-docs.deepseek.com/guides/thinking_mode/)
