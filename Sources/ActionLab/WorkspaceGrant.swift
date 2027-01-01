import Foundation
import CoreGraphics

/// Endpoint-local monotonic capture tick for the exact observed frame.
/// Authentication and construction by the independent observer are future
/// integration requirements; neither the task text nor a model sets this.
struct WorkspaceEndpointSnapshot {
    let target: WorkspaceTarget
    let capturedAt: TimeInterval
}

/// A grant must belong to the current independent endpoint process/session.
/// A freshly authenticated session cannot accept a previous session's grant.
/// This is the consent envelope shape, not an authenticated transport.
struct WorkspaceEndpointConsent {
    let session: UUID
    let approval: UUID
    let nonce: UUID
}

/// An independent endpoint's *logical* grant ledger. This is not a native
/// adapter: it owns no OS events, permissions, process handles, or delivery
/// API. The ordinary host still has no workspace-system capability.
/// A future separately reviewed endpoint must provide its own authenticated
/// operator grant, trustworthy target snapshots, local release watchdog,
/// and effect observer; this ledger cannot establish those facts itself.
@MainActor final class WorkspaceGrantLedger {
    enum Phase: Equatable { case empty, prepared, consumed, began, releasePending, released, verified, revoked }
    let session = UUID()
    private(set) var phase: Phase = .empty
    private(set) var released = true
    private(set) var command: WorkspaceCommand?
    private var usedApprovals = Set<UUID>()
    private var usedNonces = Set<UUID>()
    private var wasStopped = false
    private var attempted = false
    private var deliveryConfirmed = false
    private var acknowledged: Date?
    private var acknowledgedTick: TimeInterval?
    private var latestObservation: ReviewedDispatch.Observation?
    private var latestTick: TimeInterval?
    private let tools: Set<ReviewedTool>
    private let clock: () -> TimeInterval
    private let now: () -> Date
    private var lastAttempt: TimeInterval?

    init(tools: Set<ReviewedTool>, clock: @escaping () -> TimeInterval,
         now: @escaping () -> Date) {
        self.tools = tools
        self.clock = clock
        self.now = now
    }

    /// The current endpoint snapshot must be independently acquired, not
    /// reconstructed from model proposals or from the host's request.
    private func matches(_ cmd: WorkspaceCommand, snapshot: WorkspaceEndpointSnapshot, exact: Bool, bindCapture: Bool = true) -> Bool {
        let target = snapshot.target
        let tick = clock()
        guard snapshot.capturedAt.isFinite, tick.isFinite, (0...1).contains(tick - snapshot.capturedAt),
              (!bindCapture || observationAdvances(snapshot)),
              case let .workspace(pid, window) = cmd.frame.scope, pid > 1, window > 0,
              cmd.frame.sequence > 0, cmd.revision < UInt64.max,
              cmd.step.allowed(by: tools),
              target.grants.contains(cmd.step.tool), target.independentIdentity,
              target.foreground, target.unobstructed, target.trusted,
              cmd.bounds.width > 0, cmd.bounds.height > 0,
              [cmd.bounds.minX, cmd.bounds.minY, cmd.bounds.maxX, cmd.bounds.maxY].allSatisfy({ $0.isFinite }),
              cmd.geometry == target.geometry, cmd.focus == target.focus, cmd.bounds == target.bounds,
              cmd.frame.scope == target.observation.scope,
              cmd.frame.generation == target.observation.generation,
              target.observation.sequence >= cmd.frame.sequence,
              target.observation.timestamp >= cmd.frame.timestamp,
              (0...1).contains(now().timeIntervalSince(target.observation.timestamp)),
              (!exact || cmd.frame == target.observation),
              cmd.expires.isFinite, clock().isFinite, clock() < cmd.expires
        else { return false }
        switch cmd.step {
        case .sample, .shiftRight: return target.editable && !target.protectedField
        case .click, .scroll: return true
        }
    }

    /// The same frame must preserve its exact endpoint capture tick.
    /// A newer frame must advance both clocks and sequence. Do not accept
    /// a renewed timestamp for the same sequence or an out-of-order frame.
    private func observationAdvances(_ snapshot: WorkspaceEndpointSnapshot) -> Bool {
        guard let previous = latestObservation, let tick = latestTick else { return false }
        let frame = snapshot.target.observation
        if frame.sequence == previous.sequence { return frame == previous && snapshot.capturedAt == tick }
        return frame.sequence > previous.sequence && frame.timestamp > previous.timestamp && snapshot.capturedAt > tick
    }

    private func remember(_ snapshot: WorkspaceEndpointSnapshot) {
        latestObservation = snapshot.target.observation
        latestTick = snapshot.capturedAt
    }

    /// Call only after an independent endpoint consent path, for the exact
    /// single-use host approval. Preparing does not begin input.
    func prepare(_ cmd: WorkspaceCommand, consent: WorkspaceEndpointConsent, snapshot: WorkspaceEndpointSnapshot) -> Bool {
        let start = clock()
        guard released, [.empty, .verified, .revoked].contains(phase),
              consent.session == session, consent.approval == cmd.approval, consent.nonce == cmd.nonce,
              usedApprovals.count < 8, !usedApprovals.contains(cmd.approval), !usedNonces.contains(cmd.nonce),
              cmd.expires > start, cmd.expires <= start + 3,
              lastAttempt.map({ start - $0 >= 0.5 }) ?? true,
              matches(cmd, snapshot: snapshot, exact: true, bindCapture: false)
        else { return false }
        usedApprovals.insert(cmd.approval)
        usedNonces.insert(cmd.nonce)
        command = cmd
        wasStopped = false
        attempted = false
        deliveryConfirmed = false
        acknowledged = nil
        acknowledgedTick = nil
        remember(snapshot)
        phase = .prepared
        return true
    }

    /// An endpoint must consume before beginning, and check again at the
    /// actual delivery boundary. No time extension or focus replacement.
    func consume(_ cmd: WorkspaceCommand, snapshot: WorkspaceEndpointSnapshot) -> Bool {
        guard phase == .prepared, command == cmd else { return false }
        guard matches(cmd, snapshot: snapshot, exact: true) else { revokeBeforeBegin(); return false }
        remember(snapshot)
        phase = .consumed
        return true
    }

    /// This is bookkeeping for an attempt, not an event. If the caller later
    /// fails or cannot determine whether input started, release remains owed.
    func recordAttempt(_ cmd: WorkspaceCommand, snapshot: WorkspaceEndpointSnapshot) -> Bool {
        guard phase == .consumed, command == cmd else { return false }
        guard matches(cmd, snapshot: snapshot, exact: true) else { revokeBeforeBegin(); return false }
        remember(snapshot)
        lastAttempt = clock()
        attempted = true
        released = false
        phase = .began
        return true
    }

    /// An attempt is not delivery. An independent endpoint adapter must
    /// separately supply the exact matching delivery count (one); a missing,
    /// duplicate or stale outcome cannot become a receipt. This method never
    /// synthesizes delivery evidence or actual OS input.
    func confirmDelivery(_ cmd: WorkspaceCommand, count: Int, snapshot: WorkspaceEndpointSnapshot) -> Bool {
        guard phase == .began, command == cmd, !wasStopped else { return false }
        guard !deliveryConfirmed, count == 1, matches(cmd, snapshot: snapshot, exact: false)
        else { stop(); return false }
        remember(snapshot)
        deliveryConfirmed = true
        return true
    }

    /// Stop is intentionally not gated by fresh geometry, focus, or time.
    /// The exact original command must remain available for local release.
    /// The caller cannot reinterpret stopping as successful delivery.
    @discardableResult func stop() -> WorkspaceCommand? {
        switch phase {
        case .prepared, .consumed: revokeBeforeBegin()
        case .began, .releasePending:
            wasStopped = true
            phase = .releasePending
            return command
        case .released:
            wasStopped = true
            phase = .revoked
        case .empty, .verified, .revoked: break
        }
        return nil
    }

    private func revokeBeforeBegin() {
        wasStopped = true
        phase = .revoked
    }

    /// Endpoint observable evidence from an independent release operation.
    /// Releasing the exact command twice is harmless; other requests cannot
    /// retire held input. An uncertain release remains owed.
    func confirmRelease(_ cmd: WorkspaceCommand, confirmed: Bool) -> Bool {
        guard command == cmd, attempted else { return false }
        if released && [.released, .verified, .revoked].contains(phase) { return true }
        guard phase == .began || phase == .releasePending else { return false }
        guard confirmed else { phase = .releasePending; wasStopped = true; return false }
        released = true
        phase = wasStopped ? .revoked : .released
        return true
    }

    /// No receipt until exact attempt and independently confirmed release.
    /// Repeated reads of that receipt are not a second action.
    func receipt(_ cmd: WorkspaceCommand, snapshot: WorkspaceEndpointSnapshot) -> WorkspaceAck? {
        guard phase == .released, command == cmd, released, !wasStopped, deliveryConfirmed else { return nil }
        guard matches(cmd, snapshot: snapshot, exact: false) else { stop(); return nil }
        remember(snapshot)
        if acknowledged == nil { acknowledged = now(); acknowledgedTick = clock() }
        return WorkspaceAck(command: cmd, count: 1, released: true)
    }

    /// An ACK is not verified delivery. Require a later same-generation
    /// independently derived effect tied to the exact nonce and step.
    func verify(_ cmd: WorkspaceCommand, snapshot: WorkspaceEndpointSnapshot, effect: WorkspaceEffect) -> Bool {
        guard phase == .released, command == cmd, released, !wasStopped else { return false }
        guard let ack = acknowledged, let ackTick = acknowledgedTick, snapshot.capturedAt > ackTick,
              matches(cmd, snapshot: snapshot, exact: false),
              effect.nonce == cmd.nonce, effect.frame == snapshot.target.observation,
              effect.frame.sequence > cmd.frame.sequence,
              effect.frame.timestamp > cmd.frame.timestamp, effect.frame.timestamp > ack,
              effect.verifies(cmd.step) else { stop(); return false }
        remember(snapshot)
        phase = .verified
        return true
    }
}
