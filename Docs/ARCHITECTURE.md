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
