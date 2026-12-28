# M3 local image acceptance

## Verified

- Direct Swift build and default CLI passed. No arguments means disabled.
- Two injected transport groups passed. Checks cover destination and tag rejection, default denial, unsupported requests, one-unit budget, PNG payload, schema flags, busy service, low memory, remote metadata, transport failure, wrong model, incomplete and malformed results, timeout and cancellation. The five offline router regression groups passed.
- Ollama 0.40.25 on loopback reported a local qwen3.8:27b NVFP4 tag of 19,442,267,551 bytes with no loaded models. Cloud was disabled for this temporary server. The CLI queried tags and running models successfully and stopped before generation. The temporary idle server was stopped.
- On 32 GiB, free plus file-backed pages were about 6.1 GiB at the final check. Compressed memory occupied about 8 GiB and swap usage was about 1.36 GiB. CPU was about 79% idle. The guard requires the model file size plus 4 GiB (about 22.1 GiB total). This heuristic counts potentially reclaimable pages and does not guarantee available capacity.

## Pending one real trial

Zero generation calls. No measured inference latency, CPU or RSS, no verified visual judgment, no capture or private OCR input. No cloud or video support. HTTP redirect protection was reviewed in code only.

1. Use a trusted local Ollama service with cloud disabled. If already installed and idle with no listener, run `OLLAMA_HOST=127.0.0.1:11434 OLLAMA_NO_CLOUD=1 ollama serve` in a separate terminal. Do not replace a running service or download a model.
2. Run `./Scripts/run-local.sh --check qwen3.8:27b`. Stop on refusal, memory pressure or competing workloads. The CLI rejects any loaded model to avoid disturbing existing sessions.
3. Only when safe, run `./Scripts/run-local.sh --local qwen3.8:27b` once. Observe server and runner CPU and RSS during the trial. Expect one 128 × 64 PNG with red and blue halves, verdict changed and confidence in [0,1]. Record headers_ms and total_ms including preflight for the latter. HTTP headers do not measure first-token latency. A single correct answer cannot establish general vision accuracy.
4. Check the runner has unloaded. Stop only a temporary server started for this test when idle.

The [Ollama generate API](https://docs.ollama.com/api/generate) request disables thinking and streaming, sets keep_alive to zero, limits prediction to 48 tokens and uses a 60-second router deadline. No model text or image is logged by the CLI.
