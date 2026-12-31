import AppKit

private struct InvalidProvider: LayoutProvider {
    func propose(_ request: LayoutRequest) throws -> Data {
        guard request.reading.window == nil, request.reading.counters == nil,
              request.reading.regions.allSatisfy({ $0.label.isSlot }),
              AdviceInput(request) == nil else { fatalError("unredacted provider request") }
        let suggestion = try LocalLayoutProvider().propose(request)
        return Data(String(decoding: suggestion, as: UTF8.self)
            .replacingOccurrences(of: request.ticket.uuidString, with: UUID().uuidString).utf8)
    }
}

@main @MainActor enum WindowQueryChecks {
    typealias Item = (String, CGRect, Float)
    static let window = WorkspaceReading.Window(pid: 23, number: 7, bounds: CGRect(x: -400, y: 40, width: 960, height: 540))!
    static let task = "点击「REPORT」；点击「ARCHIVE」滚动2行"

    static func render(_ swap: Bool, tick: Int) -> CGImage {
        let context = CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let prior = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.current = prior }
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 960, height: 540).fill()
        let font = NSFont.monospacedSystemFont(ofSize: 52, weight: .bold)
        for (i,title) in (swap ? ["ARCHIVE","REPORT"] : ["REPORT","ARCHIVE"]).enumerated() {
            (title as NSString).draw(at: NSPoint(x: 45 + i*495, y: 445 - i*125),
                                     withAttributes: [.font: font, .foregroundColor: NSColor.black])
        }
        ("MASKED" as NSString).draw(at: NSPoint(x: 50, y: 30),
                                   withAttributes: [.font: font, .foregroundColor: NSColor.black])
        NSColor.blue.setFill()
        CGRect(x: tick % 800, y: 290, width: 10, height: 6).fill()
        return context.makeImage()!
    }

    static func main() async throws {
        for bad in ["点击「」","点击「REPORT」；发送", "点击「A」输入内容", "点击「A」滚动9行",
                    "点击「A」；点击左侧「A」", "点击「X」；点击「Y」；点击「Z」；点击「Q」；点击「R」",
                    "点击「X」输入A选中；点击「Y」输入A选中；点击「Z」输入B选中", "点击「a\nb」"] {
            precondition(WindowQuery(bad) == nil)
        }
        let a = CGRect(x: 0.08, y: 0.2, width: 0.18, height: 0.08)
        let b = CGRect(x: 0.72, y: 0.2, width: 0.18, height: 0.08)
        let repeated: [Item] = [("项目 7",a,1),("项目 7",b,1)]
        let base = UUID()
        func locate(_ text: String, _ items: [Item]) -> CGRect? {
            guard let q = WindowQuery(text), let r = q.regions(items) else { return nil }
            return WorkspaceReading(source: base, sequence: 1, timestamp: Date(), losses: 0,
                window: window, regions: r).target(.first)
        }
        precondition(locate("点击「项目 7」", repeated) == nil)
        precondition(locate("点击左侧「项目 7」", repeated) == a && locate("点击右侧「项目 7」", repeated) == b)
        precondition(locate("点击「File」", [("FILE",a,1)]) == nil)
        precondition(locate("点击「File」", [("File",a,0.7)]) == nil)
        precondition(locate("点击「File」", [("File",a,1),("other",a,1)]) == nil)
        let blocked = WorkspaceReview(task, feed: { fatalError("fixture fallback") })
        blocked.begin()
        precondition(!blocked.active && blocked.token == nil)
        print("PASS exact selectors, zones, collision, confidence, grammar, budget and absent source")
        let pipe = PerceptionPipeline(rate: 2, masked: [CGRect(x: 0, y: 0.5, width: 1, height: 0.5)], refineLocalLabels: true)
        defer { pipe.cancel() }
        var now = 1.0, seq = 0, source = UUID()
        var items: [Item] = []
        let date = { Date(timeIntervalSince1970: now) }
        let feed: WindowQuery.Feed = { query in
            guard let selected = query.regions(items) else { return nil }
            return WorkspaceReading(source: source, sequence: seq, timestamp: date(), losses: 0,
                                    window: window, regions: selected)
        }
        func review(_ input: String = task, provider: LayoutProvider = LocalLayoutProvider()) -> WorkspaceReview {
            WorkspaceReview(input, feed: { fatalError("fallback") }, windowFeed: feed,
                            provider: provider, clock: { now }, date: date)
        }
        func observe(_ swap: Bool) async throws {
            let n = pipe.snapshot().completed
            now += 0.55
            pipe.offer(render(swap, tick: seq * 20), timestamp: date(), arrival: now)
            for _ in 0..<500 {
                let snapshot = pipe.snapshot()
                if snapshot.completed > n, let frame = snapshot.observation {
                    precondition(frame.timestamp == date() && snapshot.failures == 0 && snapshot.replaced == 0)
                    items = frame.elements.map { ($0.text, $0.bounds, $0.confidence) }
                    precondition(locate("点击「MASKED」", items) == nil)
                    seq += 1
                    return
                }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            fatalError("worker timeout")
        }
        func settle(_ r: WorkspaceReview) async throws {
            for _ in 0..<400 where r.phase == .planning || r.draining || r.deciding { try await Task.sleep(nanoseconds: 5_000_000) }
            r.poll()
        }
        for swap in [false,true] {
            try await observe(swap)
            let model = review()
            model.begin()
            try await observe(swap)
            model.poll()
            try await settle(model)
            let report = locate("点击「REPORT」", items)
            guard let report = report, (report.midX > 0.5) == swap, (report.midY > 0.25) == swap else {
                fatalError("target missing or mislocated in layout \(swap)")
            }
            for i in 1...3 {
                guard let token = model.token, !model.canAsk else { fatalError("step \(i) swapped=\(swap) \(model.message)") }
                model.approve(token)
                try await settle(model)
                precondition(model.phase == .checking)
                try await observe(swap)
                model.poll()
                try await settle(model)
                precondition(model.completed == i && model.released)
                if i == 1 {
                    try await observe(swap)
                    model.poll()
                    try await settle(model)
                }
            }
            precondition(model.phase == .complete && model.receipts.count == 2)
            print("PASS synthetic layout swapped=\(swap), masked OCR, 3/3 reviewed memory effects")
        }
        func advance(_ r: WorkspaceReview) { seq += 1; now += 0.55; r.poll() }
        let invalid = review("点击「REPORT」", provider: InvalidProvider())
        invalid.begin()
        advance(invalid)
        try await settle(invalid)
        precondition(invalid.phase == .failed && invalid.completed == 0)
        for mode in ["replace", "lost", "uncertain", "stop"] {
            let r = review("点击「REPORT」输入A选中")
            r.begin()
            advance(r)
            try await settle(r)
            let ticket = r.token!
            if mode == "uncertain" { r.approve(ticket); try await settle(r); r.stop() }
            if mode == "replace" { source = UUID() }
            let saved = items
            if mode == "lost" { items.removeAll() }
            if mode == "stop" { r.stop() }
            advance(r)
            r.approve(ticket)
            precondition(r.completed == 0 && r.released && r.token == nil)
            if mode == "uncertain" { precondition(r.requiresReconciliation && !r.canBegin) }
            items = saved
        }
        print("PASS altered proposal, source replacement, target loss, uncertain delivery, stop")
    }
}
