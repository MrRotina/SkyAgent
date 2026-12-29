# M5 offline session checkpoint

The initial independent prototype started from the merged desktop board tree. PR #11 hardware routing remains pending. The CLI has no capture, microphone, speech, network, model, action or disk storage connection. The executable only uses synthetic typed goals and receipts.

Run `./Scripts/run-session.sh demo` for a three-step local example and `./Scripts/run-session.sh test` for deterministic fault injection. The direct entry point on the target Mac completed sample, classify and summarize, then cleared the receipt history. Tests passed for one worker, invalid result, wrong ticket, unverified receipt, provider disconnect, explicit reconnect and resume, replacing a goal, emergency stop, cancellation-resistant late completion and a bounded 21-step run.

At most one evaluation may be outstanding. Interruption invalidates its ticket synchronously. New work is refused until that worker returns, even if the provider ignores cancellation. No automatic reconnect or replay occurs. An unresponsive provider can therefore keep the slot occupied. Pause retains verified steps. Replacement drops old evidence. Stop is latched until explicit clear. Clear drops session references but cannot erase copies retained by a provider.

The maximum synchronous invalidation time in one five-case run was 34,750 ns. This is a local measurement only. It excludes worker drainage, user input latency, media, network and remote cancellation. No end-to-end deadline is claimed.

Future work includes a cancellable media transport. Evaluate WebRTC and LiveKit against latency, privacy, reconnect and deployment cost before adding dependencies. Voice remains optional. Simulated commands use fixed tokens. Audio playback cancellation remains open. Microphone, real providers and persisted memory require separate scope decisions.

## Interactive session and deadlines

Run `./Scripts/run-session.sh interactive`. Try `inspect`, `confirm`, `next`, `history`, `disconnect`, `connect`, `next`, `resume`, `clear` and `quit`. Each command is an exact local control. There is no shell execution, model input or transcript storage. Input waits outside the main actor. A targeted run verified one sample receipt, a blocked advance after reconnection, explicit resume, and zero retained steps after clear and exit.

A five-second default deadline applies to each evaluation, configurable in tests from 1 to 60,000 ms. The watchdog invalidates the active turn and cancels the worker. Dispatch and completion independently check monotonic time. A non-cooperative provider may keep the sole slot occupied even after timeout. A timeout requires an explicit new plan. No remote effects or refunds are implied. The 50 ms test injected a late valid receipt after timeout and verified one call, zero committed steps and no resume or automatic retry. A second five-case interruption run observed a maximum of 125,083 ns for synchronous state invalidation. Timing varies with load.

## Desktop acceptance

The release build from Scripts/build-app.sh passed the following checks through 离线任务 on the target Mac. The capture window stayed idle. Each evaluation uses a 1.5 s synthetic delay.

1. Select 检查样本. Advancing was disabled until confirmation. Simulated 暂停 during step one left 0/3 verified. Resume and manually advance to 1/3.
2. Disconnect and reconnect. Progress remained 1/3 and advancement stayed disabled until resume. Two further manual advances completed 3/3 with verified receipts.
3. Simulated 改为比较 discarded history and required fresh confirmation. Simulated 停止 during evaluation latched stop at 0/3. Clear returned to 0/0.
4. Close during evaluation of the 21-step plan. Reopening showed an empty task and disabled advancement.

The direct test suite also passed stale approval, rejected transcript approval, reconnect before confirmation, deadline and fault injection, five cancellation paths and a complete 21-step run. The demo and interactive CLI passed. Xcode 14.2 SwiftPM built SkyAgent and ran SkyAgentSession via the 5.7 manifest. The 5.9 manifest was not exercised. At this initial checkpoint recovery was in memory only. No live speech recognition, external effects or persistent session storage were tested or added.

## Optional desktop recovery

Only 暂停并保存 writes a snapshot. It interrupts pending work and atomically replaces one file under Application Support in SkyAgent/OfflineTasks. Save again for later progress. Closing, stopping, clearing the current task or completing a plan leaves that snapshot unchanged. 删除存档 removes the file independently. No automatic load, approval, replay, synchronization or upload occurs.

Format v1 has five bytes for version, synthetic goal, rounds (1–10), completed prefix length and disconnected flag, followed by a 32-byte SHA-256 checksum for accidental corruption. The checksum provides no authentication or encryption. No identifiers, approvals, receipt bodies, commands, media, credentials or user settings are serialized. Saved progress is labeled separately from new receipts. This format must stay isolated from real actions. The folder requests backup exclusion. Deletion makes no secure erasure guarantee.

Release GUI check at 257c25b passed on the target Mac. Started empty, saved a disconnected 1/3 inspection, quit the app and verified exit. On relaunch the panel opened empty. 恢复存档 showed disconnected 1/3. 模拟重连 required fresh confirmation. Manual steps two and three completed 3/3. Deleted the test snapshot, cleared memory and confirmed no snapshot remained. Capture stayed idle.

Scripts/run-session.sh test passed including replacement, restart, late completion after save, invalid count, truncation, extra bytes, wrong version, checksum mismatch, missing file, repeated erase and refusal of a directory at the file path. No power-loss or disk-full injection was performed.
