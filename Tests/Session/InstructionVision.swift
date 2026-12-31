import AppKit

/// Headless seam from the same pixels and Home submission to the receipt log.
/// All identities and approvals here are synthetic. No system events.
@main @MainActor enum InstructionVision {
    static func main() async throws {
        let pipeline = PerceptionPipeline(rate: 2, masked: [CGRect(x: 0,y: 0.5,width: 1,height: 0.5)])
        defer { pipeline.cancel() }
        let source = UUID()
        let bounds = CGRect(x: 0, y: 0, width: 960, height: 540)
        let window = WorkspaceReading.Window(pid: 42, number: 19, bounds: bounds)!
        var t = 1.0
        let date = { Date(timeIntervalSince1970: t) }
        func observation() async throws {
            let context = CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let n = pipeline.snapshot().completed
            let previous = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            WorkspacePattern.draw(in: bounds, tick: 2400 + n * 150)
            NSGraphicsContext.current = previous
            t += 0.55
            pipeline.offer(context.makeImage()!, timestamp: date(), arrival: t)
            for _ in 0..<400 {
                let snap = pipeline.snapshot()
                if snap.completed > n {
                    precondition(snap.completed == n+1 && snap.failures == 0 && snap.replaced == 0)
                    return
                }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            fatalError("no observation")
        }
        let feed: WindowQuery.Feed = { query in
            let s = pipeline.snapshot()
            guard let frame = s.observation,
                  let regions = query.regions(frame.elements.map { ($0.text,$0.bounds,$0.confidence) })
            else { return nil }
            return WorkspaceReading(source: source, sequence: s.completed, timestamp: frame.timestamp,
                                    losses: 0, window: window, regions: regions)
        }
        try await observation()
        var home = TaskHome()
        home.input = "请先在 SEARCH 输入 B 并选中，然后到 FILTER 向下翻三行，最后查看 DETAILS"
        home.plan(using: { text in
            let snap = pipeline.snapshot()
            guard let frame = snap.observation else { throw WindowInstruction.Failure.stale }
            return try WindowInstruction(text: text, labels: frame.elements.map { $0.text }, feed: feed, now: date())
        }, workbench: true)
        guard let request = home.request, let instruction = request.instruction else {
            fatalError(home.interpretationError ?? "no request")
        }
        let task = WorkspaceReview(request.text, feed: { fatalError("unexpected fallback") },
                                   windowFeed: instruction.bind(feed), clock: { t }, date: date)
        task.begin()
        for _ in 0..<32 where task.active {
            switch task.phase {
            case .locating, .checking: try await observation()
            case .planning, .pending:
                for _ in 0..<300 where task.phase == .planning || task.draining || task.deciding {
                    try await Task.sleep(nanoseconds: 5_000_000)
                }
            case .review:
                for _ in 0..<300 where task.deciding { try await Task.sleep(nanoseconds: 5_000_000) }
                guard let ticket = task.token, !task.canAsk, !task.cooling else { fatalError("approval unavailable") }
                task.approve(ticket)
            default: fatalError("unexpected state")
            }
            task.poll()
        }
        precondition(task.phase == .complete && task.completed == 6 && task.receipts.count == 3)
        precondition(task.released && !task.requiresReconciliation && task.adviceCount == 0)
        print("PASS dedicated renderer → Vision → Home → six simulated confirmations and effects, observations", pipeline.snapshot().completed)
    }
}
