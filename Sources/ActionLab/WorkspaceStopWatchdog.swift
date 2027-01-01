import Foundation

/// Non-input fixture boundary, not an OS event adapter or a grant. The endpoint
/// must provide bounded, nonblocking operations and independent release proof.
/// No app/window/permission/event APIs are owned or invoked here.
protocol WorkspaceWatchdogFixture: Sendable {
    /// A return of false means an attempt's outcome is unknown, not a refusal.
    func attempt(_ request: UUID) -> Bool
    /// True only if the exact fixture resource independently reports released.
    func release(_ request: UUID) -> Bool
}

/// Endpoint-local, single-use watchdog. The timer lives with the endpoint, not
/// the caller's waiting task. It can revoke and release without a fresh host
/// request. No ACK or delivery proof is synthesized from a stop.
actor WorkspaceStopWatchdog {
    enum Reason: String, Sendable { case completed, stop, disconnected, timeout, cancelled, attemptUnknown }
    enum Disposition: String, Sendable { case released, releaseUnknown, refused }
    struct Outcome: Equatable, Sendable {
        let request: UUID
        let reason: Reason
        let disposition: Disposition
        let attempted: Bool
    }
    private struct Active {
        let request: UUID
        let fixture: any WorkspaceWatchdogFixture
        let deadline: ContinuousClock.Instant
        let continuation: CheckedContinuation<Outcome, Never>
    }
    private let clock = ContinuousClock()
    private let boundRequest: UUID
    init(request: UUID) { self.boundRequest = request }
    private var active: Active?
    private var timer: Task<Void, Never>?
    private var terminal: Outcome?
    private var consumed = false

    /// One request for this endpoint session. Unknown or released outcomes are
    /// terminal. The exact request is never replayed, renewed, or replaced.
    func run(request: UUID, occupancy: Duration, fixture: any WorkspaceWatchdogFixture) async -> Outcome {
        guard request == boundRequest, !consumed, occupancy > .zero, occupancy <= .seconds(3) else {
            return Outcome(request: request, reason: .cancelled, disposition: .refused, attempted: false)
        }
        consumed = true
        let deadline = clock.now.advanced(by: occupancy)
        return await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                if Task.isCancelled || clock.now >= deadline {
                    let reason: Reason = Task.isCancelled ? .cancelled : .timeout
                    let result = Outcome(request: request, reason: reason, disposition: .refused, attempted: false)
                    terminal = result
                    continuation.resume(returning: result)
                    return
                }
                active = Active(request: request, fixture: fixture, deadline: deadline, continuation: continuation)
                // Detached endpoint timer is not cancelled by the host task.
                timer = Task.detached { [self, clock] in
                    do {
                        try await clock.sleep(until: deadline, tolerance: .zero)
                        _ = await self.stop(request: request, reason: .timeout)
                    } catch {
                        // Only the terminal transition cancels this timer.
                    }
                }
                guard fixture.attempt(request) else {
                    _ = stop(request: request, reason: .attemptUnknown)
                    return
                }
                // If the synchronous fixture took longer than expected,
                // stop immediately rather than wait for the timer's actor hop.
                if clock.now >= deadline { _ = stop(request: request, reason: .timeout) }
            }
        }, onCancel: {
            Task { [self] in _ = await self.stop(request: request, reason: .cancelled) }
        })
    }

    /// Independent endpoint stop/disconnect boundary. Wrong requests cannot
    /// retire a lease. A repeated matching stop returns the exact prior
    /// outcome without release side effects. No continuation is resumed twice.
    @discardableResult
    func stop(request: UUID, reason: Reason = .stop) -> Outcome? {
        guard request == boundRequest else { return nil }
        if let terminal = terminal { return terminal }
        guard let active = active else {
            // Authenticated matching Stop may arrive before the queued run.
            // Seal the session instead of allowing a delayed attempt.
            consumed = true
            let result = Outcome(request: request, reason: reason, disposition: .refused, attempted: false)
            terminal = result
            return result
        }
        let reason: Reason = clock.now >= active.deadline ? .timeout : reason
        self.active = nil
        timer?.cancel(); timer = nil
        let released = active.fixture.release(request)
        let outcome = Outcome(request: request, reason: reason,
                              disposition: released ? .released : .releaseUnknown, attempted: true)
        terminal = outcome
        active.continuation.resume(returning: outcome)
        return outcome
    }

    func isActive(request: UUID) -> Bool { active?.request == request }
}
