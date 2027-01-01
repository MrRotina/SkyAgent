import Foundation
import CoreGraphics

@main @MainActor enum WorkspaceGrantChecks {
    private final class Clock {
        var seconds: TimeInterval = 100
        var date: Date { Date(timeIntervalSince1970: seconds) }
    }

    private static let pid: Int32 = 2345
    private static let window: UInt32 = 4321
    private static let bounds = CGRect(x: 20, y: 30, width: 320, height: 160)
    private static let tools = ReviewedTool.memory

    @MainActor private struct Trial {
        let time: Clock
        let ledger: WorkspaceGrantLedger
        let command: WorkspaceCommand
        init(_ step: BoardTask.ReviewedStep = .click(30, 40), tools: Set<ReviewedTool> = WorkspaceGrantChecks.tools) {
            let clock = Clock()
            time = clock
            ledger = WorkspaceGrantLedger(tools: tools, clock: { clock.seconds }, now: { clock.date })
            let frame = ReviewedDispatch.Observation(scope: .workspace(pid: pid, window: window),
                                                       generation: UUID(), sequence: 1, timestamp: clock.date)
            command = WorkspaceCommand(board: UUID(), revision: 0, approval: UUID(), frame: frame,
                                       step: step, bounds: bounds, geometry: UUID(), focus: UUID(), expires: 103)
        }
        func snapshot(frame: ReviewedDispatch.Observation? = nil, geometry: UUID? = nil,
                      focus: UUID? = nil, identity: Bool = true, foreground: Bool = true,
                      visible: Bool = true, trusted: Bool = true, editable: Bool = true,
                      protected: Bool = false, grants: Set<ReviewedTool> = WorkspaceGrantChecks.tools,
                      bounds replacement: CGRect? = nil, capturedAt: TimeInterval? = nil) -> WorkspaceEndpointSnapshot {
            let reading = frame ?? command.frame
            let target = WorkspaceTarget(observation: frame ?? command.frame, geometry: geometry ?? command.geometry,
                            focus: focus ?? command.focus, bounds: replacement ?? command.bounds,
                            independentIdentity: identity, foreground: foreground, unobstructed: visible,
                            trusted: trusted, editable: editable, protectedField: protected, grants: grants)
            return WorkspaceEndpointSnapshot(target: target, capturedAt: capturedAt ?? (reading == command.frame ? 100 : time.seconds))
        }
        func consent(session: UUID? = nil, approval: UUID? = nil, nonce: UUID? = nil) -> WorkspaceEndpointConsent {
            WorkspaceEndpointConsent(session: session ?? ledger.session, approval: approval ?? command.approval, nonce: nonce ?? command.nonce)
        }
        func arm() {
            precondition(ledger.prepare(command, consent: consent(), snapshot: snapshot()))
            precondition(ledger.consume(command, snapshot: snapshot()))
            precondition(ledger.recordAttempt(command, snapshot: snapshot()))
        }
        func later(sequence: Int = 2, generation: UUID? = nil, scope: ReviewedDispatch.Scope? = nil) -> ReviewedDispatch.Observation {
            ReviewedDispatch.Observation(scope: scope ?? command.frame.scope, generation: generation ?? command.frame.generation,
                                         sequence: sequence, timestamp: time.date)
        }
    }

    @MainActor private final class RefusalProbe: WorkspacePort {
        let target: WorkspaceTarget
        var begins = 0, consumes = 0, releases = 0
        init(target: WorkspaceTarget) { self.target = target }
        func snapshot(for request: WorkspaceCommand) -> WorkspaceTarget? { target }
        func consumeGrant(for request: WorkspaceCommand) -> Bool { consumes += 1; return true }
        func begin(_ request: WorkspaceCommand) throws { begins += 1 }
        func release(_ request: WorkspaceCommand) -> Bool { releases += 1; return true }
        func receipt(for request: WorkspaceCommand) -> WorkspaceAck? {
            WorkspaceAck(command: request, count: 1, released: true)
        }
        func effect(for request: WorkspaceCommand, observation: ReviewedDispatch.Observation) -> WorkspaceEffect? { nil }
    }

    static func main() {
        // This executable links no AppKit, accessibility or input-posting adapter.
        precondition(ReviewedTool.workspaceSystem.isEmpty)
        let cases: [(BoardTask.ReviewedStep, WorkspaceEffect.Change)] = [
            (.click(30, 40), .mark(previous: 4, current: 5, x: 30, y: 40)),
            (.scroll(30, 40, -3), .scroll(previousLine: 6, currentLine: 3)),
            (.sample("B"), .insertion(previousLength: 2, currentLength: 3, matchedSample: true)),
            (.shiftRight(100), .selection(anchor: 2, before: 2, after: 3, modifiersReleased: true))
        ]
        for (step, change) in cases {
            let t = Trial(step)
            let l = t.ledger, c = t.command
            precondition(!l.consume(c, snapshot: t.snapshot()))
            precondition(!l.recordAttempt(c, snapshot: t.snapshot()))
            precondition(!l.prepare(c, consent: t.consent(approval: UUID()), snapshot: t.snapshot()))
            t.arm()
            precondition(!l.released && l.receipt(c, snapshot: t.snapshot()) == nil)
            precondition(!l.recordAttempt(c, snapshot: t.snapshot()))
            precondition(l.confirmDelivery(c, count: 1, snapshot: t.snapshot()))
            precondition(l.confirmRelease(c, confirmed: true))
            precondition(l.confirmRelease(c, confirmed: true))
            let ack = l.receipt(c, snapshot: t.snapshot())
            precondition(ack?.command == c && ack?.count == 1 && ack?.released == true)
            t.time.seconds += 0.2
            let frame = t.later()
            let effect = WorkspaceEffect(nonce: c.nonce, frame: frame, change: change)
            precondition(l.verify(c, snapshot: t.snapshot(frame: frame), effect: effect))
            precondition(l.phase == .verified && l.released)
            precondition(!l.prepare(c, consent: t.consent(), snapshot: t.snapshot(frame: frame)))
        }
        print("PASS four bounded independent logical grant shapes, release and post-ACK effects")

        for reject in ["tool", "grant", "identity", "background", "occlusion", "trust", "geometry", "focus", "bounds", "generation", "scope", "future", "stale", "protected", "notEditable", "expiry"] {
            let text = reject == "protected" || reject == "notEditable"
            let t = Trial(text ? .sample("A") : .click(30,40), tools: reject == "tool" ? [] : tools)
            let c = t.command
            if reject == "future" { t.time.seconds -= 0.1 }
            if reject == "stale" { t.time.seconds += 1.1 }
            if reject == "expiry" { t.time.seconds += 3 }
            let frame = reject == "generation" ? t.later(generation: UUID()) :
                reject == "scope" ? t.later(scope: .clickTarget(pid: pid, window: window)) : c.frame
            let snapshot = t.snapshot(frame: frame, geometry: reject == "geometry" ? UUID() : nil,
                focus: reject == "focus" ? UUID() : nil, identity: reject != "identity",
                foreground: reject != "background", visible: reject != "occlusion", trusted: reject != "trust",
                editable: reject != "notEditable", protected: reject == "protected",
                grants: reject == "grant" ? [] : tools, bounds: reject == "bounds" ? CGRect(x: 0,y: 0,width: 1,height: 1) : nil)
            precondition(!t.ledger.prepare(c, consent: t.consent(), snapshot: snapshot), reject)
            precondition(t.ledger.released && t.ledger.phase == .empty, reject)
        }
        print("PASS sixteen independent consent and target refusal cases")

        for boundary in ["consume", "begin", "before", "during", "after", "expired", "noACK", "wrongNonce", "staleEffect", "wrongEffect"] {
            let t = Trial()
            let l = t.ledger, c = t.command
            precondition(l.prepare(c, consent: t.consent(), snapshot: t.snapshot()))
            if boundary == "before" {
                precondition(l.stop() == nil && l.phase == .revoked)
                precondition(!l.consume(c, snapshot: t.snapshot()))
            } else if boundary == "consume" {
                precondition(!l.consume(c, snapshot: t.snapshot(focus: UUID())) && l.phase == .revoked)
            } else {
                precondition(l.consume(c, snapshot: t.snapshot()))
                if boundary == "begin" {
                    precondition(!l.recordAttempt(c, snapshot: t.snapshot(geometry: UUID())))
                    precondition(l.phase == .revoked && l.released)
                    continue
                }
                precondition(l.recordAttempt(c, snapshot: t.snapshot()))
                if boundary == "during" || boundary == "expired" {
                    if boundary == "expired" { t.time.seconds += 4 }
                    precondition(l.stop() == c && l.phase == .releasePending)
                    precondition(!l.confirmRelease(c, confirmed: false) && !l.released)
                    precondition(l.stop() == c && l.confirmRelease(c, confirmed: true))
                    precondition(l.phase == .revoked && l.receipt(c, snapshot: t.snapshot()) == nil)
                } else {
                    precondition(l.confirmDelivery(c, count: 1, snapshot: t.snapshot()))
                    precondition(l.confirmRelease(c, confirmed: true))
                    if boundary == "after" {
                        precondition(l.stop() == nil && l.phase == .revoked)
                        precondition(l.receipt(c, snapshot: t.snapshot()) == nil)
                        continue
                    }
                    if boundary != "noACK" { precondition(l.receipt(c, snapshot: t.snapshot()) != nil) }
                    t.time.seconds += 0.2
                    let frame = boundary == "staleEffect" ? c.frame : t.later()
                    let effect = WorkspaceEffect(nonce: boundary == "wrongNonce" ? UUID() : c.nonce, frame: frame,
                        change: .mark(previous: 0, current: boundary == "wrongEffect" ? 2 : 1, x: 30, y: 40))
                    precondition(!l.verify(c, snapshot: t.snapshot(frame: frame), effect: effect))
                    precondition(l.phase == .revoked && l.released)
                }
            }
            precondition(!l.prepare(c, consent: t.consent(), snapshot: t.snapshot()))
        }
        print("PASS stop, changed target, expiry, uncertain release, replay and unverified effects")
        for mode in ["noDelivery", "duplicateDelivery", "badCount", "expiredDelivery", "wrongCommand"] {
            let t = Trial()
            let l = t.ledger, c = t.command
            t.arm()
            if mode == "wrongCommand" {
                let other = Trial().command
                precondition(!l.confirmDelivery(other, count: 1, snapshot: t.snapshot()))
                precondition(!l.confirmRelease(other, confirmed: true) && !l.released)
            } else if mode == "duplicateDelivery" {
                precondition(l.confirmDelivery(c, count: 1, snapshot: t.snapshot()))
                precondition(!l.confirmDelivery(c, count: 1, snapshot: t.snapshot()))
            } else if mode == "badCount" {
                precondition(!l.confirmDelivery(c, count: 2, snapshot: t.snapshot()))
            } else if mode == "expiredDelivery" {
                t.time.seconds += 4
                precondition(!l.confirmDelivery(c, count: 1, snapshot: t.snapshot()))
            }
            precondition(l.confirmRelease(c, confirmed: true))
            precondition(l.receipt(c, snapshot: t.snapshot()) == nil, mode)
        }
        print("PASS no receipt for missing, duplicate, wrong-scope or expired delivery evidence")

        for mode in ["otherSession", "wrongNonce", "oldTick", "futureTick", "changedTick"] {
            let t = Trial(), c = t.command
            let l = t.ledger
            if mode == "changedTick" {
                precondition(l.prepare(c, consent: t.consent(), snapshot: t.snapshot()))
                t.time.seconds += 0.2
                precondition(!l.consume(c, snapshot: t.snapshot(capturedAt: t.time.seconds)))
                precondition(l.phase == .revoked)
            } else {
                let consent = t.consent(session: mode == "otherSession" ? UUID() : nil,
                                        nonce: mode == "wrongNonce" ? UUID() : nil)
                let tick = mode == "oldTick" ? t.time.seconds - 1.1 : mode == "futureTick" ? t.time.seconds + 0.1 : t.time.seconds
                precondition(!l.prepare(c, consent: consent, snapshot: t.snapshot(capturedAt: tick)))
            }
        }
        print("PASS session/nonce-bound consent and independent monotonic capture freshness")

        // A fresh session invalidates a previously approved envelope for the
        // very same command. Counters are session-bounded, not persisted.
        let old = Trial()
        let replacement = WorkspaceGrantLedger(tools: tools, clock: { old.time.seconds }, now: { old.time.date })
        precondition(!replacement.prepare(old.command, consent: old.consent(), snapshot: old.snapshot()))
        let clock = Clock()
        let budget = WorkspaceGrantLedger(tools: tools, clock: { clock.seconds }, now: { clock.date })
        func newCommand() -> (WorkspaceCommand, WorkspaceEndpointConsent, WorkspaceEndpointSnapshot) {
            let frame = ReviewedDispatch.Observation(scope: .workspace(pid: pid, window: window),
                                                       generation: UUID(), sequence: 1, timestamp: clock.date)
            let c = WorkspaceCommand(board: UUID(), revision: 0, approval: UUID(), frame: frame,
                                     step: .click(30,40), bounds: bounds, geometry: UUID(), focus: UUID(), expires: clock.seconds + 3)
            let target = WorkspaceTarget(observation: frame, geometry: c.geometry, focus: c.focus, bounds: bounds,
                independentIdentity: true, foreground: true, unobstructed: true, trusted: true, editable: true,
                protectedField: false, grants: tools)
            return (c, WorkspaceEndpointConsent(session: budget.session, approval: c.approval, nonce: c.nonce),
                    WorkspaceEndpointSnapshot(target: target, capturedAt: clock.seconds))
        }
        for i in 0..<8 {
            let (c, consent, snapshot) = newCommand()
            precondition(budget.prepare(c, consent: consent, snapshot: snapshot))
            precondition(budget.consume(c, snapshot: snapshot))
            precondition(budget.recordAttempt(c, snapshot: snapshot))
            precondition(budget.stop() == c && budget.confirmRelease(c, confirmed: true))
            if i == 0 {
                let (next, grant, frame) = newCommand()
                precondition(!budget.prepare(next, consent: grant, snapshot: frame))
            }
            clock.seconds += 0.6
        }
        let (ninth, grant, frame) = newCommand()
        precondition(!budget.prepare(ninth, consent: grant, snapshot: frame))
        print("PASS stale session replay refusal, 500ms cooldown and eight-grant cap")

        for mode in ["restamp", "sequenceRegression"] {
            let t = Trial(), c = t.command
            let l = t.ledger
            t.arm()
            t.time.seconds += 0.2
            let newer = t.later()
            let delivered = mode == "restamp" ? t.snapshot() : t.snapshot(frame: newer)
            precondition(l.confirmDelivery(c, count: 1, snapshot: delivered))
            precondition(l.confirmRelease(c, confirmed: true))
            let stale = mode == "restamp" ? t.snapshot(capturedAt: t.time.seconds) : t.snapshot()
            precondition(l.receipt(c, snapshot: stale) == nil)
            precondition(l.phase == .revoked)
        }
        print("PASS same-frame restamping and observed sequence regression refusal")

        // Even an optimistic fake port cannot unlock the ordinary host.
        let t = Trial()
        let port = RefusalProbe(target: t.snapshot().target)
        let actuator = WorkspaceActuator(port: port, now: { t.time.date }, clock: { t.time.seconds })
        precondition(actuator.submit(t.command, current: { true }) == .refused)
        precondition(port.begins == 0 && port.consumes == 0 && port.releases == 0)
        print("PASS workspaceSystem remains empty; injected port receives no grants or delivery calls")

    }
}
