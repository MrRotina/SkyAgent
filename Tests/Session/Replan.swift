import Foundation

@main @MainActor enum Replan {
    static func main() async {
        let epoch = UUID()
        for mode in ["approve", "second", "confirmed", "partial", "pause", "loss", "deadline", "expired"] {
            var now = 1.0
            var connected = true
            let lease = MarkerLease(epoch: epoch, redLeft: true, arrival: now) { connected }
            var offers = [ProposalReview]()
            lease.follow("visual scroll blue 3", clock: { now }) { item,x,y,n in
                precondition(x == (offers.isEmpty ? 239 : 79) && y == 79 && n == 3)
                offers.append(item)
            }
            let first = offers[0], token = first.token!
            if mode == "confirmed" || mode == "partial" { precondition(first.confirm(token)) }
            if mode == "partial" {
                precondition(first.advance(token))
                while first.draining { await Task.yield() }
                first.refresh()
                precondition(first.receipts.count == 1)
            }
            if mode == "pause" { lease.revoke() }
            if mode == "loss" { connected = false }
            func update(_ side: Bool) {
                now += 1
                lease.observe(epoch: epoch, redLeft: side, arrival: now, now: now)
            }
            if mode == "deadline" || mode == "expired" {
                for _ in 1...9 { update(true) }
                if mode == "deadline" { now -= 0.5 }
            }
            update(false)
            precondition(first.phase == .stopped && !first.advance(token))
            if ["confirmed", "partial", "pause", "loss", "expired"].contains(mode) {
                precondition(offers.count == 1 && !lease.valid(now))
                continue
            }
            precondition(offers.count == 2)
            let next = offers[1]
            precondition(next.frame != first.frame && next.ticket != first.ticket && next.source != first.source)
            precondition(next.captured == first.captured && !next.confirm(token) && !next.advance(next.token!))
            if mode == "second" { update(true) }
            if mode == "deadline" { update(false); next.refresh() }
            if mode == "approve" {
                for _ in 1...2 {
                    update(false)
                    let id = next.token!
                    precondition(next.confirm(id) && next.advance(id))
                    while next.draining { await Task.yield() }
                    next.refresh()
                }
                precondition(next.phase == .complete && next.released)
            } else {
                precondition(next.phase == .stopped && offers.count == 2 && next.receipts.isEmpty)
            }
        }
        print("PASS one replacement, stale approval, confirmed and partial veto, pause, loss, original deadline, 2/2 receipts")
    }
}
