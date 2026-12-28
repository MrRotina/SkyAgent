# M4 first slice — synthetic actions only

## Scope

A separate SwiftUI application owns one 320 × 160 logical board. Only this synthetic application and the current window UUID are allowed. Point coordinates are integer values in [0,320) × [0,160). The key type is limited to space, left and right with 20–1500 ms holds. Starts must be at least 500 ms apart. Plans use the current board revision and monotonic time, expire after ten seconds and cannot be future-dated. Replacing a plan invalidates its confirmation. Clearing the board requires a distinct confirmation. There is no direct path from model output.

The audit contains action kind, outcome code and duration only. The lab has no persistent log. It generates no OS mouse or keyboard events, does not use Accessibility, and never inspects another app. Esc is local to the active lab. Losing active state requests emergency cancellation. This does not establish a system-wide emergency stop.

## Evidence

Direct optimized build and signature verification passed. Four offline groups passed:

- Hosting layout, app and window mismatch, stale revision, stale and future timestamps, invalid coordinates and durations, rate boundary.
- Double-dispatch refusal, rate limit, one-use confirmation, expiry and verified board reset.
- Simulated hold completion, cancellation, emergency stop, release and bounded audit.
- Failure after simulated key down, missing postcondition, target replacement during hold and failed release with reset blocked.

The built application was opened and exercised on the synthetic board. A mark at (210,80) produced one verified mark. Clear execution remained disabled until confirmation and then returned the count to zero. During a 1,500 ms simulated hold, Esc produced a cancelled event at 873 ms elapsed, zero completed taps, released state and a latched stop. This elapsed time includes the delay before pressing Esc. It is not a measurement of stop latency. The lab was closed.

## Remaining work

No real executor, system input, AX permission, cross-app target verification or game interaction was implemented or tested. A future system executor needs explicit authorization, independent target identity and focus checks, and a separate safety review. Prior M3 work verifies single-image requests only. Native live video and local Ollama inference remain unverified.
