import Foundation
import CoreGraphics

@main @MainActor enum GateChecks {
    static func main() {
        let owner: Int32 = 777
        let instance = UUID(), frame = CGRect(x: 100, y: 100, width: 320, height: 160)
        func observation(tick: Double = 10, pid: Int32 = owner, window: Int = 8,
                         rect: CGRect = frame, focused: Bool = true, owns: Bool = true,
                         ax: Bool = true, post: Bool = true) -> LocalInputSnapshot {
            LocalInputSnapshot(instance: instance, pid: pid, window: window, geometry: rect,
                               point: CGPoint(x: rect.midX, y: rect.midY), tick: tick,
                               focused: focused, ownsPoint: owns, accessible: ax, postAllowed: post)
        }
        for op: LocalInputOperation in [.centerClick, .spaceTap] {
            let gate = LocalInputGate(owner: owner)
            let approval = gate.prepare(op, snapshot: observation(), now: 10)!
            let attempt = gate.consume(approval, current: observation(tick: 10.1), now: 10.1)!
            precondition(gate.consume(approval, current: observation(tick: 10.2), now: 10.2) == nil)
            precondition(gate.state == .reserved && gate.markSubmitted(attempt) && !gate.markSubmitted(attempt))
            var receipt = LocalInputReceipt(token: attempt.token, operation: op)
            receipt.observe(token: attempt.token, operation: op, pressed: true, eligible: true)
            receipt.observe(token: attempt.token, operation: op, pressed: false, eligible: true)
            precondition(gate.confirm(receipt) && gate.state == .confirmed)
            precondition(gate.prepare(op, snapshot: observation(), now: 10) == nil)
        }
        let rejected = [observation(tick: 10.1, pid: 778), observation(tick: 10.1, window: 9),
                        observation(tick: 10.1, rect: frame.offsetBy(dx: 1, dy: 0)),
                        observation(tick: 10.1, focused: false), observation(tick: 10.1, owns: false),
                        observation(tick: 10.1, ax: false), observation(tick: 10.1, post: false),
                        observation(tick: 9), observation(tick: 10)]
        for bad in rejected {
            let gate = LocalInputGate(owner: owner)
            let approval = gate.prepare(.centerClick, snapshot: observation(), now: 10)!
            precondition(gate.consume(approval, current: bad, now: 10.1) == nil && gate.state == .stopped)
        }
        let expired = LocalInputGate(owner: owner)
        let old = expired.prepare(.centerClick, snapshot: observation(), now: 10)!
        precondition(expired.consume(old, current: observation(tick: 19), now: 19) == nil)
        let stopped = LocalInputGate(owner: owner)
        let cancelled = stopped.prepare(.centerClick, snapshot: observation(), now: 10)!
        stopped.stop()
        precondition(stopped.consume(cancelled, current: observation(tick: 10.1), now: 10.1) == nil)
        let reserved = LocalInputGate(owner: owner)
        let prior = reserved.prepare(.spaceTap, snapshot: observation(), now: 10)!
        let unused = reserved.consume(prior, current: observation(tick: 10.1), now: 10.1)!
        reserved.stop()
        precondition(reserved.state == .stopped && !reserved.markSubmitted(unused))
        let forged = LocalInputGate(owner: owner)
        let authenticReview = forged.prepare(.spaceTap, snapshot: observation(), now: 10)!
        let authentic = forged.consume(authenticReview, current: observation(tick: 10.1), now: 10.1)!
        let wrongTicket = LocalInputGate.Attempt(id: authentic.id, operation: .centerClick, token: authentic.token)
        precondition(!forged.markSubmitted(wrongTicket) && forged.state == .stopped && !forged.markSubmitted(authentic))
        for bad in [0, 1, 2] {
            let gate = LocalInputGate(owner: owner)
            let approval = gate.prepare(.spaceTap, snapshot: observation(), now: 10)!
            let attempt = gate.consume(approval, current: observation(tick: 10.1), now: 10.1)!
            precondition(gate.markSubmitted(attempt))
            var receipt = LocalInputReceipt(token: attempt.token, operation: .spaceTap)
            if bad == 0 { receipt.observe(token: attempt.token, operation: .spaceTap, pressed: false, eligible: true) }
            if bad == 1 { receipt.observe(token: attempt.token, operation: .centerClick, pressed: true, eligible: true) }
            if bad == 2 { receipt.observe(token: attempt.token, operation: .spaceTap, pressed: true, eligible: true) }
            precondition(!gate.confirm(receipt) && gate.state == .unknown)
            precondition(gate.consume(approval, current: observation(tick: 10.2), now: 10.2) == nil)
        }
        print("PASS one-shot local click and key admission, independent matching receipts, stale geometry, focus, permission, stop and unknown no-retry cases")
    }
}
