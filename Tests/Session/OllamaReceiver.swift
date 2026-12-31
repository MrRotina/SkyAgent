import AppKit
import SkyAgentModels

@main @MainActor enum OllamaReceiver {
    static func main() async throws {
        let port = UInt16(CommandLine.arguments[1])!
        let receiver = OllamaLoopback(testPort: port)
        let pipeline = PerceptionPipeline(rate: 2, masked: [CGRect(x:0,y:0.5,width:1,height:0.5)],
                                          keepWorkbenchImage: true)
        let source = UUID()
        let rect = CGRect(x:0,y:0,width:960,height:540)
        let window = WorkspaceReading.Window(pid: 42, number: 19, bounds: rect)!
        var clock = 1.0
        func observe() async throws {
            let n = pipeline.snapshot().completed
            let c = CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let prior = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            WorkspacePattern.draw(in: rect, tick: n)
            NSGraphicsContext.current = prior
            c.setFillColor(red: CGFloat(n % 2), green: 0, blue: 0, alpha: 1)
            c.fill(CGRect(x:10,y:300,width:8,height:8))
            clock += 0.55
            pipeline.offer(c.makeImage()!, timestamp: Date(), arrival: clock)
            for _ in 0..<300 {
                if pipeline.snapshot().completed > n { return }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            fatalError("missing offscreen observation")
        }
        let feed: WindowQuery.Feed = { query in
            let snapshot = pipeline.snapshot()
            guard let frame = snapshot.observation,
                  let regions = query.regions(frame.elements.map { ($0.text,$0.bounds,$0.confidence) }) else { return nil }
            return WorkspaceReading(source: source, sequence: snapshot.completed, timestamp: frame.timestamp,
                                    losses: 0, window: window, regions: regions)
        }
        let image: WorkbenchImage = { offer in
            guard offer.source == source else { return nil }
            return pipeline.filteredWorkbenchImage(sequence: offer.observation, timestamp: offer.captured)
        }
        for tag in ["", "local", "name:cloud", "registry/org:tag", "remote:tag\n", "../:tag"] {
            precondition(!OllamaWindow.validTag(tag))
        }
        var home = TaskHome()
        home.input = "点击「SEARCH」滚动2行"
        home.planLocally(model: "fixture:local", image: nil, resolve: nil, transport: receiver)
        precondition(home.request == nil)
        home.planLocally(model: "fixture:local", image: image, resolve: nil, transport: receiver)
        let item = home.request!
        let model = item.ollama!
        let review = WorkspaceReview(item.text, feed: { nil }, windowFeed: feed, stepProvider: model,
                                     taskID: item.id, clock: { clock })
        try await observe()
        let old = pipeline.snapshot()
        review.begin()
        try await observe()
        precondition(pipeline.filteredWorkbenchImage(sequence: old.completed, timestamp: old.observation!.timestamp) == nil)
        review.poll()
        func settle() async throws {
            for _ in 0..<500 where review.deciding || review.draining || review.phase == .planning {
                try await Task.sleep(nanoseconds: 4_000_000)
            }
            review.poll()
        }
        for n in 0..<2 {
            try await settle()
            guard let token = review.token, review.completed == n, !review.canAsk else { fatalError(review.message) }
            review.approve(token)
            try await settle()
            precondition(review.phase == .checking)
            try await observe()
            review.poll()
        }
        let usage = await review.planning.router.usage()
        precondition(review.completed == 2 && review.released && usage.attempts == 2 && usage.retries == 0)
        print("PASS Home → offscreen Vision → two loopback proposals → separate confirmations and verified receipts")
        for mode in ["missing","remote","wrong","expired","invalid","redirect","cancel"] {
            var next = TaskHome()
            next.input = "点击「SEARCH」"
            next.planLocally(model: "fixture:local", image: image, resolve: nil, transport: receiver)
            let req = next.request!
            let r = WorkspaceReview(req.text, feed: { nil }, windowFeed: feed, stepProvider: req.ollama!,
                                    taskID: req.id, clock: { clock })
            r.begin()
            try await observe()
            r.poll()
            if mode == "cancel" {
                try await Task.sleep(nanoseconds: 200_000_000)
                precondition(r.deciding)
                r.stop()
                try await Task.sleep(nanoseconds: 500_000_000)
            } else {
                for _ in 0..<500 where r.phase == .planning || r.deciding {
                    try await Task.sleep(nanoseconds: 4_000_000)
                }
            }
            let u = await r.planning.router.usage()
            precondition(!r.active && r.token == nil && r.completed == 0 && u.attempts == 1 && u.successes == 0, mode)
        }
        pipeline.cancel()
        precondition(pipeline.snapshot().observation == nil)
        print("PASS explicit tag, missing source, expired frame, residency, remote, digest, expiry, malformed result, redirect and stop")
    }
}
