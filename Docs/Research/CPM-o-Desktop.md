# Desktop Agent research — 2026-12-28

Reviewed public source and official GitHub docs, not an executed deployment or comparison benchmark.

- [CPM-o Desktop](https://github.com/OpenBMB/CPM-o-Desktop), Apache-2.0: supports real-time foreground and separate background task orchestration, tools/MCP, desktop local helper. Native desktop Apple Silicon supported; app screen sharing documentation requires macOS 15+. This establishes client support, not on-device model throughput.
- [Provider wire dialect](https://github.com/OpenBMB/CPM-o-Desktop/blob/main/packages/core/src/plugins/o5-adapter/wire-dialect.ts): Semantic V5 encodes an omni input append with one visual frame and audio in the long-lived session. Do not infer 30 FPS reasoning from continuous camera/screen data.
- [Configuration reference](https://github.com/OpenBMB/CPM-o-Desktop/blob/main/docs/config-reference.md): CUA default ASR-based planner path differs from o5 direct tool mode; the latter's default instructions describe ~1 FPS screen observations. Raw foreground archival defaults and credential handling need review for a privacy-first project; do not inherit them.
- [VideoLLM-online](https://github.com/showlab/videollm-online), Apache-2.0: asynchronous visual encoding/model inference; published NVIDIA benchmark is not evidence for M1 Pro.
- [Peekaboo](https://github.com/openclaw/Peekaboo), MIT: useful future Accessibility and screenshot/coordinate tool reference, not a continuous model stream.
- [StreamForest](https://github.com/MCG-NJU/StreamForest): streaming event memory and short temporal window. Check license and dependencies independently before reuse.
- [ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit): native screen capture; bounded framework queue depth and independent application-level latest-only consumption.

Decision: build original native Swift M0 and keep provider/transport separate. No third-party code was copied, cloned, or installed. The API research and authorization-gated experiments are in Docs/PROVIDERS.md.
