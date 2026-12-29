# M4 isolated press research

Run `./Scripts/test-isolated.sh`. It compiles the single-button receiver and the AX and Carbon adapters, then runs only the fake driver. It does not launch the receiver, register a shortcut, request permissions or call another app. The release app has no route to these files.

Sixteen offline cases passed on the target Mac. They cover disabled approval, missing trust, shortcut conflict, emergency stop before confirmation, trust loss, focus loss, obstruction, expiry, replaced window, unexpected state, incorrect confirmation, ambiguous delivery failure, stop after dispatch, missing acknowledgement, one verified delivery and interruption just before sending. Replays produced no extra calls. Registered mock handlers were removed after terminal outcomes.

## Proposed live boundary

Use a separate signed test controller and its own embedded com.skyagent.pressfixture child. The launcher must pin the actual launched child, validate the bundled code identity and read exactly one handshake through a private pipe. Only one fresh trial per process. Require explicit operator approval and a separate confirmation while the blank target remains frontmost. No controller UI or launcher is enabled in this checkpoint.

The controller would need its own Accessibility authorization. Probe trust cannot be reused. Only the focused, identified Mark 0 button may receive one semantic AXPress. The target rejects late calls and loses eligibility when focus is lost. Confirm Mark 1 on the same child. Never fall back to pointer or keyboard posting. No screen capture, Input Monitoring, key stream or cloud data is required by this design.

Register Control–Option–Command–K only for the short trial. Abort on registration conflict. Check the five-second deadline again immediately before dispatch. A stop after dispatch or missing acknowledgement leaves an uncertain outcome with no retry. A synchronous AX call cannot be recalled. Hotkey delivery and timer polling depend on the event loop and have no guaranteed latency. No key or mouse button is held.

Before live approval, finish controller packaging, confirmation without stealing focus, and teardown on process exit. Validate shortcut conflicts, focus, AX identifiers, single delivery and cancellation on that fixture alone. All of these live behaviors remain unverified.
