import Foundation

private struct Provider: LayoutProvider {
    enum Fault { case none, wrongSource, wait }
    let fault: Fault
    func propose(_ request: LayoutRequest) throws -> Data {
        precondition(request.reading.window == nil && AdviceInput(request) == nil)
        precondition(request.program.goals.allSatisfy { $0.label.isSlot })
        if fault == .wait { Thread.sleep(forTimeInterval: 0.08) }
        let data = try LocalLayoutProvider().propose(request)
        if fault == .wrongSource {
            return Data(String(decoding: data, as: UTF8.self)
                .replacingOccurrences(of: request.reading.source.uuidString, with: UUID().uuidString).utf8)
        }
        return data
    }
}

@main @MainActor enum InstructionChecks {
    static func main() async throws {
        let text = "请先在 REPORT 输入 B 并选中，然后到 ARCHIVE 向下翻三行，最后查看 HOME"
        let labels = ["ARCHIVE", "HOME", "REPORT"]
        var positions: [CGFloat] = [0.1, 0.45, 0.75]
        var now = 1.0, sequence = 1, source = UUID()
        let date = { Date(timeIntervalSince1970: now) }
        let window = WorkspaceReading.Window(pid: 99, number: 22, bounds: CGRect(x: 30, y: 35, width: 900, height: 500))!
        var duplicate = false
        let feed: WindowQuery.Feed = { query in
            var items: [(String,CGRect,Float)] = zip(labels,positions).map { label, x in
                (label, CGRect(x: x, y: 0.1, width: 0.15, height: 0.1), 1)
            }
            if duplicate { items.append(("HOME", CGRect(x: 0.7,y: 0.35,width: 0.1,height: 0.1),1)) }
            guard let regions = query.regions(items) else { return nil }
            return WorkspaceReading(source: source, sequence: sequence, timestamp: date(), losses: 0, window: window, regions: regions)
        }
        let resolver: WindowInstruction.Resolver = {
            try WindowInstruction(text: $0, labels: labels, feed: feed, now: date())
        }
        for bad in ["请不要点击 HOME", "请点击 HOME 然后删除记录", "查看 MISSING", "帮我在 HOME 填入 C", "点击 HOME 和 REPORT"] {
            precondition((try? resolver(bad)) == nil)
        }
        duplicate = true
        precondition((try? resolver("请点一下 HOME")) == nil)
        precondition((try? resolver("请点一下右侧HOME")) != nil)
        duplicate = false
        precondition((try? WindowInstruction(text: text, labels: labels, feed: feed, now: date()+2)) == nil)
        func make(_ text: String, _ fault: Provider.Fault = .none) -> WorkspaceReview {
            var home = TaskHome()
            home.input = text
            home.offerAdvisor = true
            home.plan(using: resolver, workbench: true)
            guard let request = home.request, let instruction = request.instruction,
                  !request.allowsLayoutAdvice else { fatalError(home.interpretationError ?? "route") }
            let r = WorkspaceReview(request.text, feed: { fatalError("unbound") },
                windowFeed: instruction.bind(feed), provider: Provider(fault: fault), clock: { now }, date: date)
            r.begin()
            return r
        }
        func advance(_ review: WorkspaceReview) {
            sequence += 1
            now += 0.54
            review.poll()
        }
        func settle(_ review: WorkspaceReview) async throws {
            for _ in 0..<300 where review.phase == .planning || review.draining || review.deciding {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            review.poll()
        }
        func perform(_ review: WorkspaceReview) async throws {
            guard let approval = review.token, !review.canAsk else { fatalError(review.message) }
            review.approve(approval)
            try await settle(review)
            precondition(review.phase == .checking)
            advance(review)
            if review.phase == .locating { advance(review) }
            try await settle(review)
        }
        let flow = make(text)
        advance(flow)
        try await settle(flow)
        precondition(flow.total == 6)
        for _ in 0..<6 { try await perform(flow) }
        precondition(flow.phase == .complete && flow.released && flow.receipts.count == 3 && flow.completed == 6)
        print("PASS task entry, three grounded targets, six approved memory steps and post-receipt observations")
        let spatial = make("请从左到右依次点击 REPORT、HOME 和 ARCHIVE")
        advance(spatial)
        try await settle(spatial)
        precondition(spatial.itinerary[0].contains("ARCHIVE"))
        try await perform(spatial)
        let old = spatial.token!
        positions.swapAt(1,2)
        advance(spatial)
        spatial.approve(old)
        precondition(spatial.token == nil && spatial.completed == 1)
        advance(spatial)
        try await settle(spatial)
        advance(spatial)
        precondition(spatial.itinerary[1].contains("REPORT") && spatial.token != old)
        try await perform(spatial)
        try await perform(spatial)
        precondition(spatial.completed == 3 && spatial.receipts.count == 3)
        print("PASS live reordering invalidates consent and preserves verified prefix")
        for mode in ["source","late","cancel","tamper","unknown","limit"] {
            let r = make(text, mode == "tamper" ? .wrongSource : ["late","cancel"].contains(mode) ? .wait : .none)
            advance(r)
            if mode == "late" { now += 1.6; r.poll() }
            if mode == "cancel" { r.stop() }
            try await settle(r)
            if mode == "source" { source = UUID(); advance(r) }
            if mode == "unknown" {
                r.approve(r.token!)
                try await settle(r)
                r.stop()
                precondition(r.requiresReconciliation && !r.canBegin)
            }
            if mode == "limit" {
                for _ in 0..<2 {
                    positions.swapAt(1,2)
                    advance(r)
                    if r.active { advance(r); try await settle(r) }
                }
            }
            if mode == "late" || mode == "cancel" { try await Task.sleep(nanoseconds: 130_000_000) }
            precondition(!r.active && r.completed == 0 && r.token == nil && r.released, mode)
        }
        print("PASS ambiguity, missing targets, unsupported operations, stale observation, source, timeout, stop, altered source, unknown effect and bounded replanning")
    }
}
