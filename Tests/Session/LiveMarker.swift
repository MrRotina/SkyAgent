import Foundation

@MainActor @main enum LiveMarker {
    static func main() async {
        let epoch = UUID()
        var now = 1.0
        var active = true
        func make(_ red: Bool = true) -> MarkerLease {
            MarkerLease(epoch: epoch, redLeft: red, arrival: now) { active }
        }
        let task = "visual live scroll blue 3"
        precondition(HomeProposal(task).review == nil)
        for mode in ["flip", "epoch", "rollback", "loss", "gap", "stale", "unknown", "stop"] {
            let lease = make()
            let model = HomeProposal(task, marker: { lease }, clock: { now })
            let item = model.review!
            let id = item.token!
            now += 0.1
            switch mode {
            case "loss": active = false
            case "stale": now += 3
            case "stop": model.revoke(paused: false)
            default:
                if mode == "gap" { now += 3 }
                lease.observe(epoch: mode == "epoch" ? UUID() : epoch,
                              redLeft: mode == "unknown" ? nil : mode != "flip",
                              arrival: mode == "rollback" ? now-1 : now, now: now)
            }
            model.approve(id)
            active = true
            lease.observe(epoch: epoch, redLeft: true, arrival: now+0.1, now: now+0.1)
            precondition(!lease.valid(now+0.1) && item.phase == .stopped && item.receipts.isEmpty)
        }
        print("PASS absent feed and eight latched revocations")
        let lease = make(false)
        let model = HomeProposal(task, marker: { lease }, clock: { now })
        let item = model.review!
        precondition(model.steps[0].contains("79, 79"))
        for i in 1...2 {
            now += 1.3
            lease.observe(epoch: epoch, redLeft: false, arrival: now, now: now)
            model.approve(item.token!)
            while item.draining { await Task.yield() }
            item.refresh()
            precondition(item.receipts.count == i && item.released)
        }
        precondition(item.phase == .complete)
        print("PASS mirrored blue marker, sustained fresh updates and 2/2 reviewed memory receipts")
        let changed = make()
        let queued = HomeProposal("visual live click red", marker: { changed }, clock: { now })
        let pending = queued.review!
        queued.approve(pending.token!)
        changed.revoke()
        while pending.draining { await Task.yield() }
        pending.refresh()
        precondition(pending.receipts.isEmpty && pending.released && pending.phase == .stopped)
        print("PASS queued revocation")
    }
}
