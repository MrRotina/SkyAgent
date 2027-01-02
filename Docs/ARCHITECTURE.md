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

Provider selection is by initializer injection. The offline policy rejects both local and cloud locations before dispatch, when a caller requests cloud mode without an exact fixture grant. No fallback route exists. Provider implementations are trusted compiled code. A location label cannot sandbox arbitrary injected code. Only the built-in mock is wired into the CLI. No external plug-ins are loaded.

A router owns one in-flight slot and a per-instance ledger. Requests count every submission. An admitted attempt reserves one simulated unit before suspension, including failures and retries. A task cancellation or per-attempt deadline releases the caller. A late worker retains the slot until exit and cannot publish success. Only transient errors retry, at most twice. The default timeout is 500 ms per attempt, bounded to 1–60000 ms. Each run of the CLI creates a fresh router. This is not a billing system.

The closed response schema accepts at most 4096 UTF-8 bytes with exactly four unique fields. IDs must match, verdict must fit the goal, confidence must be numeric in [0,1] and units must be the integer literal 1. Escaped keys, extra fields and actions are rejected. No executable output exists.

## M3 Flash CLI

SkyAgentFlash and SkyAgentApp share SkyAgentFlashKit, which depends on SkyAgentModels. Its router requires cloud enablement, synthetic scope and a matching fixture grant. The one-shot actor checks consent again and reserves a single attempt before suspension. Cloud retry count is always zero. The only live CLI option selects the built-in image. The synthetic observation contains fixed color labels and has no interface to OCR, capture, files or Accessibility. No tools or actions are available.

FlashTransport separates payload construction from the official HTTPS client. CredentialSource is the replacement point for a future authorized credential store. Current input is terminal-only. The transport uses an ephemeral session with no cookie, credential or URL cache storage, refuses redirects and bounds responses to 64 KiB. Only a strict two-color JSON answer is scored. API metadata is decoded separately and may include vendor extensions. The router receives a locally bound ID, one attempt unit and a binary fixture score. See M3_FLASH.md for estimates and limitations.

## Desktop test boundary

CaptureViewModel owns DesktopSession outside the sheet, so closing and reopening the panel cannot replenish the one-attempt allowance. DesktopSession is main-actor isolated and submits a closed Fixture.image through the shared router. Offline simulation uses MockProvider. Only the explicit paid button creates an official client. No screen or OCR path exists in FlashKit. The panel displays local labels, token counts and estimates without rendering server error text. The answer cannot trigger actions.

The secure field is cleared on dispatch, revocation or dismissal. A running transport may hold in-memory copies until cleanup. No credential storage is configured. Cancellation requests stop the client and do not refund a reserved attempt or guarantee server cancellation.

## Manual original window frame

CaptureViewModel freezes its single latest PreviewFrame only on explicit selection. One detached preparation at a time, no queued frames or periodic inference. WindowAnalysis uses the Vision reader on the full frame, separately from M2 filtering. SelectedFrame keeps normalized local regions and an in-memory PNG. Its preview decodes that PNG. The upload body contains that same PNG and a fixed instruction, never the source label, OCR array, timestamp or credentials in the prompt.

A dedicated child is matched by PID and window identity. Other selected windows require their own explicit confirmation. Display IDs cannot enter this route. DesktopSession checks capture epoch and source identity, re-enumerates the window before dispatch and binds one UUID to consent, router and provider. Switching, stopping, dismissal and source failure invalidate the selection and cancel pending work. A late response cannot repopulate a new session. Cancellation cannot recall bytes already transmitted. The provider accepts only a bounded, single-field summary for general windows or a two-color verdict for the dedicated fixture. Returned text has no action path.

## M4 synthetic action lab

The standalone SkyAgentActionLab target has no SkyAgent model, capture or perception dependencies. Its UI can construct only typed local plans. No decoder accepts provider or user text. A main-actor coordinator validates plan identity and observation freshness before starting and again across suspension. It keeps one task and no queue. The executor protocol exposes only synthetic board state. The sole application implementation mutates an in-memory board.

A risk grant binds to one immutable plan and is consumed on an execution attempt. Every completion releases simulated keys and compares the observed board against expected changes. Cancellation invalidates the generation. Emergency stop latches and requires a deliberate reset. Reset refuses a busy or stuck executor and a different target. Verification or executor faults halt further simulation. Audit data stays in a 32-event memory buffer.

## Offline task planning

The session passes a typed goal, round count and fresh ticket to MockProvider.propose. M3 ModelRouter validates a fixed synthetic observation response with cloud disabled, one mock unit, a 500 ms timeout and zero retries. The mock adapter maps the typed goal and verdict into a bounded operation list. Only the observation verdict crosses the mock wire. The task layer independently checks the ticket, intent, expected verdict, length, step order and remaining position. Only then can a user confirm and manually advance. Neither provider text nor external coordinates enter the executor.

One planning worker coalesces replacements to the latest goal. Stop and clear invalidate outstanding planning. Planning failure requires explicit review. Existing execution receipts and the fixed memory-board guard remain separate checks. Restored progress goes through planning again. No model approval or observation is persisted.

### Selected-window step decisions

TaskComposer injects a WindowStepProvider into the existing WorkspaceReview. The instruction resolver and layout provider still constrain the task. For each named target the host offers only the next validated memory action, opaque slot, bounded board arguments, remaining tools for that target, source, observation sequence/time, per-offer nonces and verified prefix. No raw labels, window identity, approval token, image or credentials are passed. The frame nonce is local to the offer. Source, sequence and timestamp identify the observation.

Local or mock structured observation providers return canonical bytes via offer.reply. They may propose the offered step, request another observation or stop. Altered arguments, unknown fields and stale offers fail closed. Only the host can reveal a confirmation after checking current scope, geometry and continuity again. A receipt alone cannot advance the prefix. The board revision and a fresh post-action observation must agree. Limit per review is one pending decision, 1.5 seconds per decision, two additional observations and twelve decisions including resumed approvals. A provider ignoring cancellation cannot reuse an approval. The default deterministic policy has no network or system execution route.

ClickTarget keeps its final protocol stage in memory through teardown. Submission attempted, matching ACK and one or two visual confirmations are distinct. If stopped after a native submission attempt without final verification, reconciliation is mandatory and automatic replay forbidden. No raw reply is included in the operator notice.

### Home planning session

The ordinary CaptureView accepts an injected M3 ModelProvider. Its default is the deterministic local window policy. TaskComposer passes the submitted request UUID to WorkspaceReview, which owns one WindowPlanningSession and ModelRouter for the lifetime of that task. WindowStepProvider adapts typed decisions to the same ModelProvider.send entry. A provider can also implement that entry directly and decode WindowStepOffer from the localOffer bytes.

Only local or mock structured observation providers are eligible. The router requires a matching localReview scope and reviewStep goal, with cloud, fixture forwarding and window upload grants disabled. Regular requests cannot reuse this session. The existing Flash single-image, pair and synthetic layout routes retain their separate consent contracts. This path supplies a redacted candidate, never an image, arbitrary instruction, credential or system grant.

Each decision must echo the active task, review generation, fresh observation binding, pending action and verified prefix. Revoke, pause and relocation invalidate the generation. The next step requires a matched receipt and post-action observation. Recovery cannot replenish the decision budget. Home counts up to 12 requested decisions and refuses to start a suffix that cannot fit. The router reserves an attempt before awaiting the provider, applies a 1500 ms deadline, preserves its busy slot until worker exit, and never retries review calls. The UI count is a local decision limit, not token usage or cost.

### Opt-in resident Ollama review

Home can substitute an OllamaWindow actor for the deterministic local reviewer on one dedicated synthetic workbench text-target task. It uses the same M3 router, decision count, cancellation, 1.5 second deadline and explicit memory confirmations. It can recommend the offered action, request a newer frame or stop. It cannot invent actions, access raw instructions or grant input. No fallback to DeepSeek.

The capture owner binds the image closure to its helper, selected ID, live window generation and capture epoch. Only the workbench perception worker retains one latest filtered image with its completed OCR sequence and exact timestamp. The provider verifies the binding before encoding and again after local metadata checks. The body contains a PNG of that filtered workbench, the proposed action parameters, board-relative location converted to image pixels, prior action types and ticket-scoped choices. No ordinary selected-window frame is eligible.

The transport adapts the loopback implementation from the earlier Ollama draft. Production is fixed to 127.0.0.1:11434, with redirects, proxies, credentials, cookies and caching disabled. The user must supply a trusted local service with cloud disabled. Exact local name:tag, no remote metadata, matching installed and running digests and over five seconds of remaining residency are required for every step. The first digest is pinned for this task. There is no server launch, pull, preload, unload or cold-start path. These checks cannot guarantee that an external server will not evict or reload a model between inspection and generation, adjust residency or continue computing after client cancellation. No changes to the separate cold-load trial or its safety margin.

Ollama API references: [installed tags](https://docs.ollama.com/api/tags), [running models](https://docs.ollama.com/api/ps), [generate with images and JSON schema](https://docs.ollama.com/api/generate).

### Optional per-step Flash review

Home keeps the local step router local. Only an explicit workbench selection pins the app-owned filtered image supplier. A separate one-shot Flash route uses the existing official transport, image scope, zero retries and 1450 ms model timeout. No task text, OCR transcript or window identity is included in the prompt. The PNG itself contains visible synthetic labels. Preview and encoding use the same frozen 960×540 image. A new frame cannot silently replace the preview.

Each send requires an individual ticket, a preview at most one second old and a matching live observation. The host retains task, generation, target, verified prefix and board revision. Only a matching propose, observe or stop response is accepted within the existing freshness limits. A proposal still requires manual approval for a memory action. Observation requests and subsequent steps require another grant. Four workbench grants per process are shared with layout advice, charged before dispatch without refunds. Step grants require a two-second gap. The peak estimate reserve is USD 0.0005 per grant, not a billing guarantee. Cancellation cannot recall a request already delivered.

### Selected-window read-only suggestions

After explicit window selection, opt-in local text recognition and capture start, Home defaults to read-only review. Enter and the read-only button bind both quoted and interpreted targets to the submission observation, window identity and source epoch. The panel receives aliases, normalized geometry and counters. It displays only the requested target names, proposed operations and window-relative centers after a second matching observation. Review never creates a dispatch token or calls a provider. The separate simulation button retains memory-only review. Cloud image review still requires the app-owned workbench.

A missing, ambiguous or moved target, changed window, source replacement, perception loss, stale or skipped observation clears the proposal. Marking reviewed rechecks the live observation. Closing review leaves capture running as labeled. Stop capture ends both. No screenshots or transcripts are persisted by this route.

## Layout worker lifetime during cancellation

WorkspaceReview retains its synchronous layout worker after cancellation until
the task actually returns. `layoutBusy` publishes that lifetime separately from
the task phase and board draining. End/pause/timeout immediately revoke pending
request and approval identity; the completion releases the slot first, then
checks ticket, phase and cancellation before accepting any result. A cancelled
result cannot stage a plan. Resume/edit replacement waits for actual exit.
A relocation may cancel and enter locating, but a later fresh observation
cannot start a second provider until the retained slot is released, and waiting
does not spend a request attempt. There is no automatic execution or replay.

This bounds concurrent layout calls within one review. Swift cancellation cannot
kill an uncooperative synchronous provider; it does not guarantee remote-server
termination, process-wide resource limits, or reclamation on closing a sheet.
