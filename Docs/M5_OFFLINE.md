# M5 offline session checkpoint

This independent prototype starts from the merged desktop board tree. PR #11 hardware routing remains pending. No capture, microphone, speech, network, model, action or disk-backed memory is connected. The executable only uses synthetic typed goals and receipts.

Run `./Scripts/run-session.sh demo` for a three-step local example and `./Scripts/run-session.sh test` for deterministic fault injection. The direct entry point on the target Mac completed sample, classify and summarize, then cleared the receipt history. Tests passed for one worker, invalid result, wrong ticket, unverified receipt, provider disconnect, explicit reconnect and resume, replacing a goal, emergency stop, cancellation-resistant late completion and a bounded 21-step run.

At most one evaluation may be outstanding. Interruption invalidates its ticket synchronously. New work is refused until that worker returns, even if the provider ignores cancellation. No automatic reconnect or replay occurs. An unresponsive provider can therefore keep the slot occupied. Pause retains verified steps. Replacement drops old evidence. Stop is latched until explicit clear. Clear drops session references but cannot erase copies retained by a provider.

The maximum synchronous invalidation time in one five-case run was 34,750 ns. This is a local measurement only. It excludes worker drainage, user input latency, media, network and remote cancellation. No end-to-end deadline is claimed.

Next, define a bounded, cancellable session transport and step evidence view. Evaluate WebRTC and LiveKit against latency, privacy, reconnect and deployment cost before adding dependencies. Voice remains optional. Start with simulated transcripts and playback cancellation. Microphone, real providers and persisted memory require separate scope decisions.

## Interactive session and deadlines

Run `./Scripts/run-session.sh interactive`. Try `inspect`, `next`, `history`, `disconnect`, `connect`, `next`, `resume`, `clear` and `quit`. Each command is an exact local control. There is no shell execution, model input or transcript storage. Input waits outside the main actor. A targeted run verified one sample receipt, a blocked advance after reconnection, explicit resume, and zero retained steps after clear and exit.

A five-second default deadline applies to each evaluation, configurable in tests from 1 to 60,000 ms. The watchdog invalidates the active turn and cancels the worker. Dispatch and completion independently check monotonic time. A non-cooperative provider may keep the sole slot occupied even after timeout. A timeout requires an explicit new plan. No remote effects or refunds are implied. The 50 ms test injected a late valid receipt after timeout and verified one call, zero committed steps and no resume or automatic retry. A second five-case interruption run observed a maximum of 125,083 ns for synchronous state invalidation. Timing varies with load.
