# M4 isolated press research

Run `./Scripts/test-isolated.sh`. It compiles the single-button receiver and the AX and Carbon adapters, then runs only the fake driver. It does not launch the receiver, register a shortcut, request permissions or call another app. The release app has no route to these files.

Sixteen offline cases passed on the target Mac. They cover disabled approval, missing trust, shortcut conflict, emergency stop before confirmation, trust loss, focus loss, obstruction, expiry, replaced window, unexpected state, incorrect confirmation, ambiguous delivery failure, stop after dispatch, missing acknowledgement, one verified delivery and interruption just before sending. Replays produced no extra calls. Registered mock handlers were removed after terminal outcomes.

## Dedicated controller

Run `./Scripts/build-press.sh --controller` only for an approved press trial to build the standalone ad hoc signed `build/SkyAgentPressController.app` and its embedded PressFixture. The controller checks the configured child bundle identifier and build-specific code hash before launch and verifies running code after confirmation. It pins the direct child PID, kernel start time, foreground window number and a fresh window identifier received via a bounded private pipe. There is no target selector, model connection, URL handler or command-line action in the controller. Opening it does not authorize any action. The local signature pins this build only and is not a distribution identity.

Choose 离线演练 and then 确认离线演练 in the blank target within 45 seconds. This exercises the launcher and handshake without registering a shortcut or performing an AX action. The final build verified locked defaults, target cancellation and successful confirmation with zero sends. The child exited after both outcomes. Parser checks rejected malformed messages and a self-target. An early foreground race was addressed by enabling confirmation only after the target is ready. The controller checks the direct child start timestamp via the kernel because a Launch Services date was unreliable for this launch path.

The live controller requires its own Accessibility authorization. Probe trust cannot be reused. Only the focused, identified Mark 0 button may receive one semantic AXPress. The target rejects late calls and loses eligibility when focus is lost. Confirm Mark 1 on the same child. Never fall back to pointer or keyboard posting. No screen capture, Input Monitoring, key stream or cloud data is required by this design.

Register Control–Option–Command–K only for the short trial. Abort on registration conflict. Check the five-second deadline again immediately before dispatch. A stop after dispatch or missing acknowledgement leaves an uncertain outcome with no retry. A synchronous AX call cannot be recalled. Hotkey delivery and timer polling depend on the event loop and have no guaranteed latency. No key or mouse button is held.

## Operator evidence

On the signed controller from 2ad96e2, the operator authorized Accessibility for SkyAgentPressController alone. The controller reported trust. The operator confirmed the target button trial while the application-directed shortcut had not produced a global stop. The controller verified Mark 1, zero remaining allowance and disabled replay. The child exited. This consumed the single permitted AXPress. No repeat is authorized. No other app received an action.

The default build now selects `--stop-only`. It excludes the AX delivery adapter and hides confirmation in the child. Its 45-second rehearsal registers only the stop chord. The target handles a locally delivered chord separately and reports it as local, never as a global callback. Application-directed automation verified that fallback with zero sends and child exit. The mock cases and handshake checks passed again. The updated live variant was type-checked only. A rebuild may invalidate prior ad hoc trust.

### Carbon callback regression

`./Scripts/test-stop.sh` briefly registers the actual stop chord, dispatches synthetic Carbon hotkey notifications only to its own application event target, and then unregisters it. The target Mac passed wrong signature and ID rejection, callback delivery, removal inside the callback, replay rejection and re-registration. This test neither generates keyboard input nor verifies hardware routing while a different process has focus.

The next zero-send rehearsal reached the waiting state with one fixture and ended without a global callback. Both processes were confirmed absent after closing. No conclusion about a physical keypress can be drawn from this timeout. Keep the hardware gate open.
