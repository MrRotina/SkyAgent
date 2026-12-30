import Foundation

@main @MainActor enum WindowEpochChecks {
    static func main() {
        let t = Date(timeIntervalSinceReferenceDate: 1_000)
        func at(_ ms: Int) -> Date { t.addingTimeInterval(Double(ms) / 1000) }
        func target(_ x: Int, width: Int = 960, pid: Int32 = 5, number: UInt32 = 3) -> WorkspaceReading.Window {
            WorkspaceReading.Window(pid: pid, number: number,
                                    bounds: CGRect(x: x, y: 10, width: width, height: 540))!
        }
        var gate = WorkspaceWindowEpoch()
        let initial = target(5)
        gate.observe(initial, at: t)
        precondition(gate.source(for: t, now: at(10)) == nil)
        let original = gate.source(for: at(1), now: at(10))!
        gate.observe(initial, at: at(12))
        precondition(gate.source(for: at(1), now: at(20)) == original)
        var ms = 20
        let region = WorkspaceReading.Region(text: "SEARCH", bounds: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1), confidence: 1)!
        let review = WorkspaceReview("点击 搜索", feed: {
            guard let source = gate.source(for: at(ms), now: at(ms)) else { return nil }
            return WorkspaceReading(source: source, sequence: ms / 20, timestamp: at(ms),
                                    losses: 0, window: initial, regions: [region])
        }, clock: { 1 + Double(ms) / 1000 }, date: { at(ms) })
        review.begin()
        ms = 40
        review.poll()
        guard let token = review.token else { fatalError("missing initial approval") }
        gate.observe(target(10), at: at(45))
        gate.observe(initial, at: at(50))
        ms = 60
        review.approve(token)
        precondition(review.phase == .failed && review.verified == 0 && review.released && review.token == nil)
        print("PASS stale approval refused after returning to identical coordinates")
        var ids: Set<UUID> = [original]
        let transitions: [WorkspaceReading.Window?] = [
            target(10), initial, target(5, width: 800), nil, initial, target(5, pid: 8),
            target(5, pid: 8, number: 4)
        ]
        for (index, window) in transitions.enumerated() {
            let ms = (index + 1) * 100
            gate.observe(window, at: at(ms))
            precondition(gate.source(for: at(ms - 1), now: at(ms + 20)) == nil)
            precondition(gate.source(for: at(ms + 21), now: at(ms + 20)) == nil)
            let next = gate.source(for: at(ms + 1), now: at(ms + 20))
            if window == nil { precondition(next == nil) }
            else { precondition(ids.insert(next!).inserted) }
        }
        gate = WorkspaceWindowEpoch()
        precondition(gate.source(for: at(720), now: at(750)) == nil)
        print("PASS stable geometry, delayed OCR, move/return, resize, disappearance, PID/window replacement, reset")
    }
}
