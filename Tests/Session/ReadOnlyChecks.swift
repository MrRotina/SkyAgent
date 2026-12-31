import AppKit

@main @MainActor enum ReadOnlyChecks {
    static func main() throws {
        let reader = VisionReader()
        defer { reader.cancel() }
        func read(_ tick: Int) throws -> [TextRegion] {
            let context = CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let old = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            defer { NSGraphicsContext.current = old }
            WorkspacePattern.draw(in: CGRect(x:0,y:0,width:960,height:540), tick: tick)
            return try reader.read(context.makeImage()!)
        }

        let original = try read(20), next = try read(350), moved = try read(2400)
        var labels = original, epoch = UUID(), sequence = 1, now = Date(), reads = 0
        let window = WorkspaceReading.Window(pid: 42, number: 10, bounds: CGRect(x:10,y:10,width:960,height:540))!
        let feed: WindowQuery.Feed = { query in
            reads += 1
            guard let regions = query.regions(labels.map { ($0.text, $0.bounds, $0.confidence) }) else { return nil }
            return WorkspaceReading(source: epoch, sequence: sequence, timestamp: now,
                losses: 0, window: window, regions: regions)
        }
        let resolver: WindowInstruction.Resolver = {
            try WindowInstruction(text: $0, labels: labels.map { $0.text }, feed: feed, now: now)
        }
        var empty = TaskHome()
        empty.input = "点击「SEARCH」"
        empty.selectedWindow(using: nil, readOnly: true)
        precondition(empty.request == nil && reads == 0)
        func begin(_ input: String = "点击「SEARCH」") -> ReadOnlyWindowReview {
            var home = TaskHome()
            home.input = input
            home.selectedWindow(using: resolver, readOnly: true)
            guard let item = home.request, item.readOnly, item.stepImage == nil, item.ollama == nil,
                  !item.allowsLayoutAdvice, let binding = item.instruction else { fatalError("unbound") }
            let session = ReadOnlyWindowReview(binding, feed: feed)
            session.update(now: now)
            precondition(session.state == .waiting && session.rows.isEmpty)
            return session
        }
        func advance(_ session: ReadOnlyWindowReview) {
            sequence += 1
            now.addTimeInterval(0.5)
            session.update(now: now)
        }
        let live = begin("请先在 SEARCH 输入 B 并选中，然后到 FILTER 向下翻三行，最后查看 DETAILS")
        labels = next
        advance(live)
        precondition(live.state == .ready && live.rows.count == 3)
        precondition(live.rows[0].contains("SEARCH") && live.rows[1].contains("3 行"))
        live.acknowledge(now: now)
        precondition(live.state == .reviewed)
        labels = moved
        advance(live)
        precondition(live.state == .stopped && live.rows.isEmpty)
        func placed(_ x: CGFloat) -> [TextRegion] {
            [TextRegion(text: "SEARCH", bounds: CGRect(x: x, y: 0.1, width: 0.15, height: 0.1), confidence: 1)]
        }
        labels = placed(0.1)
        let shifted = begin()
        advance(shifted)
        precondition(shifted.state == .ready && shifted.rows.first?.contains("17%") == true)
        labels = placed(0.6)
        sequence += 1; now.addTimeInterval(0.5)
        shifted.acknowledge(now: now)
        precondition(shifted.state == .stopped && shifted.rows.isEmpty)
        let delay = begin()
        now.addTimeInterval(2)
        advance(delay)
        precondition(delay.state == .stopped)
        labels = original
        let switched = begin()
        epoch = UUID()
        advance(switched)
        precondition(switched.state == .stopped)
        let old = begin()
        advance(old)
        old.acknowledge(now: now.addingTimeInterval(1.1))
        precondition(old.state == .stopped && old.rows.isEmpty)
        let gap = begin()
        sequence += 1
        advance(gap)
        precondition(gap.state == .stopped)
        let stopped = begin()
        advance(stopped)
        precondition(stopped.state == .ready)
        stopped.stop()
        let count = reads
        advance(stopped)
        precondition(stopped.rows.isEmpty && stopped.observation.isEmpty && count == reads)
        var home = TaskHome()
        let originalTask = "请先查看 SEARCH"
        home.input = originalTask
        home.selectedWindow(using: resolver, readOnly: true)
        guard let old = home.request else { fatalError("missing task") }
        home.edit(UUID())
        precondition(home.request?.id == old.id)
        home.edit(old.id)
        precondition(home.input == originalTask && home.request == nil && !home.offerAdvisor)
        home.selectedWindow(using: nil, readOnly: true)
        precondition(home.request == nil && home.input == originalTask)
        home.selectedWindow(using: resolver, readOnly: true)
        precondition(home.request?.id != old.id && home.request?.readOnly == true)
        print("PASS edit restores original text, rejects stale callbacks and requires new observation")
        print("PASS offscreen Vision → Home read-only review, 3 targets, movement, epoch, expiry, gap, stop")
    }
}
