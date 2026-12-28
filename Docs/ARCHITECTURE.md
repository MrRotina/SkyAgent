# M0 architecture

SkyAgent is a native macOS SwiftUI application, not a screenshot macro or a copy of any existing product.
Deployment minimum macOS 13. Package tools version 5.9; Swift 5 language compatibility using Swift 6 CLT.

    ScreenCaptureKit (SCStream, serial callbacks)
        -> local capture pipeline / bounded latest frame
        -> SwiftUI preview (polled independently)
        -> UI metrics (capture FPS, count, overwritten frames, size, timestamp)

M0 includes only local main-display capture and status/preview. It has no cloud provider or executor and cannot operate other apps.
Later stages add source selection, independent perception/model sampling, structured observations, capability negotiation, cancellation and validated actions. Main-display input has no dependency on a model.
Apple capture queue and application mailbox are separate. Video transport capability is not a guarantee of model FPS or action latency. See PROVIDERS.md and ADR/0001-realtime-path.md.

## M1 changes
The picker uses local ScreenCaptureKit enumeration after permission preflight. Titles are transient UI data. Start resolves the explicit display ID or window ID plus owning PID again. A window uses desktopIndependentWindow only. A display requires exclusion of this process. A one-second visibility check complements delegate errors even for static windows. A new selection stops the old session without starting the next one.

Each session owns its serial output, queueDepth 3 stream, monitor and one-slot mailbox. The UI polls independently at 30 Hz. Frame age runs from displayTime (callback date fallback) to main-thread preview assignment, excluding SwiftUI rendering. Nearest-rank P50/P95 cover the latest 300 consumed samples. Wall-clock changes can skew age. Conversion failures and overwritten images are separate, excluding upstream loss. Stop closes publication before stopping and detaching, drains callbacks and reports cleanup failures.

## M2
Each capture output retains a fixed sink with a weak reference to its own perception session. The callback offers the converted image without consuming the preview mailbox. Admission uses monotonic time. A serial worker takes one image with one replaceable pending slot per session. Stop clears the pending slot and latest result, cancels Vision and rejects late completions. A new session owns fresh detector state.

The worker masks pixels before Vision and tile comparison. Invalid masks abort processing. A second filter removes intersecting regions and likely sensitive lines. ScreenObservation holds the source timestamp, normalized top-left bounds, confidence, filtered text and changed tiles. The UI polls latest statistics. No model consumer or persistence is configured. The separate read-only AX adapter returns allowlisted roles in breadth-first order for one explicit PID, up to depth 4 and 64 nodes. Permission denial throws without prompting. No automatic AX traversal or text extraction.

## M3 offline model boundary

SkyAgentMock → ModelRouter → MockProvider → MockTransport → validated ModelResponse. This executable depends only on SkyAgentModels. It has no connection to the GUI, frame mailbox, ScreenObservation, Accessibility or an executor. Fixture is a closed enum of synthetic text, grayscale pixels and aggregate counts. A request carries a UUID, creation time, goal, scope, required capabilities and a cancellation flag. A running task can also be cancelled.

Provider selection is by initializer injection. The offline policy rejects both local and cloud locations before dispatch, including when a caller requests cloud mode. No fallback route exists. Provider implementations are trusted compiled code. A location label cannot sandbox arbitrary injected code. Only the built-in mock is wired into the CLI. No external plug-ins are loaded.

A router owns one in-flight slot and a per-instance ledger. Requests count every submission. An admitted attempt reserves one simulated unit before suspension, including failures and retries. A task cancellation or per-attempt deadline releases the caller. A late worker retains the slot until exit and cannot publish success. Only transient errors retry, at most twice. The default timeout is 500 ms per attempt, bounded to 1–60000 ms. Each run of the CLI creates a fresh router. This is not a billing system.

The closed response schema accepts at most 4096 UTF-8 bytes with exactly four unique fields. IDs must match, verdict must fit the goal, confidence must be numeric in [0,1] and units must be the integer literal 1. Escaped keys, extra fields and actions are rejected. No executable output exists.

## M3 local route

SkyAgentLocal opts into the router's local location for one synthetic image only. The app and mock executable do not link this adapter. Cloud remains disabled. The local CLI uses a fixed tag, native Ollama JSON schema, nonstreaming generation and a per-run budget of one with zero retries. The adapter binds request ID and simulated units locally before strict validation. Only a completed stop with the requested model can yield a result. An unchanged verdict fails the fixture check.

The ephemeral HTTP client pins the numeric loopback origin, disables proxies, redirects, cookies, cache and credential storage, and limits metadata to 512 KiB per reply and generation to 16 KiB. It trusts the operator's local offline daemon. Metadata checks cannot attest daemon behavior. Client cancellation cannot guarantee immediate server cleanup. See M3_LOCAL.md.
