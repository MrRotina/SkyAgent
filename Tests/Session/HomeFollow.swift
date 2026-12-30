import Foundation

@MainActor @main enum HomeFollow {
    static func main() async {
        var now = 1.0
        let epoch = UUID()
        var reads = 0
        var lease: MarkerLease!
        let marker: MarkerSource = {
            reads += 1
            lease = MarkerLease(epoch: epoch, redLeft: true, arrival: now) { true }
            return lease
        }
        let model = HomeProposal("visual follow click blue", deferLive: true, marker: marker, clock: { now })
        precondition(model.waiting && reads == 0)
        now += 20
        model.rebuild()
        let old = model.review!
        let token = old.token!
        now += 0.5
        lease.observe(epoch: epoch, redLeft: false, arrival: now, now: now)
        let new = model.review!
        precondition(old.phase == .stopped && model.replaced && model.steps[0].contains("79, 79"))
        model.approve(new.token!)
        precondition(new.phase == .review)
        now += 0.8
        model.approve(token)
        precondition(new.phase == .review && new.receipts.isEmpty)
        model.approve(new.token!)
        while new.draining { await Task.yield() }
        new.refresh()
        precondition(new.phase == .complete && new.released)
        let plain = HomeProposal("visual live scroll blue 3", deferLive: true, marker: marker, clock: { now })
        precondition(plain.waiting && reads == 1)
        plain.rebuild()
        let prior = plain.review!
        lease.revoke()
        precondition(prior.phase == .stopped && reads == 2)
        plain.revoke(paused: true)
        plain.rebuild()
        precondition(plain.review?.ticket != prior.ticket && plain.steps.count == 2 && reads == 3)
        plain.revoke(paused: false)
        precondition(plain.review == nil && !plain.waiting)
        print("PASS deferred binding, one replan, cooldown, stale token refusal, fresh confirmation and manual recovery")
    }
}
