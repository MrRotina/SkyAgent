import AppKit

@main @MainActor enum Conditions {
    static func context(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    static func markerProof() {
        let rect = CGRect(x: 0, y: 0, width: 640, height: 360)
        let dot = CGRect(x: 308, y: 168, width: 24, height: 24)
        func marker(_ blue: Bool, mixed: Bool = false) -> CGImage {
            let c = context(640, 360)
            c.setFillColor(CGColor(gray: 0, alpha: 1))
            c.fill(rect)
            c.setFillColor((blue ? NSColor.blue : NSColor.red).cgColor)
            c.fill(dot)
            if mixed {
                c.setFillColor((blue ? NSColor.red : NSColor.blue).cgColor)
                c.fill(CGRect(x: 5, y: 5, width: 3, height: 3))
            }
            return c.makeImage()!
        }
        let blue = marker(true), red = marker(false)
        for color in [false, true] {
            precondition((try? ClickTargetProof.centroid(marker(color, mixed: true), rect: rect, blue: color)) == nil)
        }
        let t = Date(), id = UUID(), approval = UUID()
        for scenario in ["pair", "wrong", "same", "stopped", "mixed", "revert", "late", "other", "badACK"] {
            var proof = ClickTargetProofGate(mode: .native, generation: id, approval: approval,
                sourceID: "fixture", rect: rect, point: CGPoint(x: 320, y: 180), submitted: t, sequence: 1)
            let line = Data("\(id) \(approval) MARK 1 1\n".utf8)
            proof.receive(line, for: scenario == "badACK" ? UUID() : approval, at: t + 0.1)
            func observe(_ image: CGImage, _ sequence: UInt64, _ delta: Double, source: String = "fixture", generation: UUID? = nil) {
                proof.observe(image, source: source, generation: generation ?? id, sequence: sequence,
                              captured: t + delta, now: t + delta + 0.01, rect: rect)
            }
            if scenario != "badACK" {
                observe(blue, 2, 0.05)
                precondition(proof.confirmedFrames == 0)
                observe(blue, 3, 0.2)
                precondition(proof.state == .visual && proof.confirmedFrames == 1)
            }
            switch scenario {
            case "wrong": observe(blue, 4, 0.3, source: "other")
            case "other": observe(blue, 4, 0.3, generation: UUID())
            case "same": observe(blue, 3, 0.2)
            case "revert": observe(red, 4, 0.3)
            case "stopped": proof.stop()
            case "mixed": observe(marker(true, mixed: true), 4, 0.3)
            case "late": observe(blue, 4, 4)
            default: break
            }
            observe(blue, 5, 0.4)
            precondition(proof.state == (scenario == "pair" ? .verified : scenario == "stopped" ? .cancelled : .uncertain))
        }
        print("PASS injected acknowledgement + frame proof, 9 paths and mixed-colour rejection, no system events")
    }

    static func main() async throws {
        markerProof()
        let rule = "当详情在搜索左侧时筛选"
        let task = rule + "，然后当搜索可见时搜索 B 并选中"
        for invalid in ["当搜索不可见时查看详情", "当详情在详情左侧时筛选", "当任意可见时搜索", "当筛选可见时", rule + "，然后发送"] {
            precondition(WorkspaceProgram(invalid) == nil)
        }
        let rect = CGRect(x: 0, y: 0, width: 960, height: 540)
        let pipeline = PerceptionPipeline(rate: 2, masked: [CGRect(x: 0, y: 0.5, width: 1, height: 0.5)])
        defer { pipeline.cancel() }
        var source = UUID(), now = 1.0
        let date = { Date(timeIntervalSince1970: now) }
        var regions = [WorkspaceReading.Region]()
        var sequence = 0
        let feed: WorkspaceFeed = {
            WorkspaceReading(source: source, sequence: sequence, timestamp: date(), losses: 0, regions: regions)
        }
        func render(_ shift: Int) async throws {
            let c = context(960, 540)
            let previous = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            WorkspacePattern.draw(in: rect, tick: shift * 2400 + sequence * 5)
            NSGraphicsContext.current = previous
            let n = pipeline.snapshot().completed
            now += 0.6
            pipeline.offer(c.makeImage()!, timestamp: date(), arrival: now)
            for _ in 0..<500 {
                let snapshot = pipeline.snapshot()
                if snapshot.completed > n, let reading = snapshot.observation {
                    precondition(reading.timestamp == date() && snapshot.failures == 0)
                    sequence += 1
                    regions = reading.elements.compactMap { .init(text: $0.text, bounds: $0.bounds, confidence: $0.confidence) }
                    return
                }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            fatalError("OCR timeout")
        }
        func settle(_ review: WorkspaceReview) async throws {
            for _ in 0..<400 where review.phase == .planning || review.draining {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            review.poll()
        }
        func model(_ text: String) -> WorkspaceReview {
            WorkspaceReview(text, feed: feed, clock: { now }, date: date)
        }
        try await render(0)
        let review = model(task)
        review.begin()
        for shift in [0, 1] {
            try await render(shift)
            review.poll()
            precondition(review.token == nil)
        }
        try await render(1)
        review.poll()
        try await settle(review)
        for i in 1...4 {
            guard let token = review.token else { fatalError("missing approval \(i): \(review.message)") }
            review.approve(token)
            try await settle(review)
            precondition(review.phase == .checking && review.completed == i - 1)
            try await render(1)
            review.poll()
            precondition(review.completed == i && review.released)
            if i == 1 {
                try await render(1)
                review.poll()
                try await settle(review)
            }
        }
        precondition(review.phase == .complete && review.receipts.count == 2)
        print("PASS offscreen AppKit → Vision → conditional plan → four approvals and memory receipts")
        func advance(_ review: WorkspaceReview) {
            sequence += 1
            now += 0.6
            review.poll()
        }
        let original = regions
        for mode in ["missing", "stop", "change", "late", "timeout", "duplicate", "pause"] {
            regions = original
            let r = model(rule)
            r.begin()
            if mode == "timeout" {
                regions = []
                for _ in 0..<14 { advance(r) }
                precondition(r.phase == .failed && r.token == nil)
                continue
            }
            advance(r)
            guard let token = r.token else { fatalError(mode) }
            switch mode {
            case "missing": regions.removeAll { $0.label == .details }
            case "duplicate": regions.append(original.first { $0.label == .details }!)
            case "change": source = UUID()
            case "pause": r.pause()
            case "late": r.approve(token); r.stop()
            default: r.stop()
            }
            advance(r)
            r.approve(token)
            precondition(r.completed == 0 && r.token == nil)
            if mode == "late" { precondition(r.requiresReconciliation) }
        }
        print("PASS conditional wait timeout, revocation, interruptions, stop after submission")
        for mode in ["resume","hard-stop","moved","different","expired","lost-after-resume"] {
            regions = original
            let r = model("当详情在搜索左侧时搜索 B 并选中")
            r.begin()
            advance(r)
            r.approve(r.token!)
            try await settle(r)
            advance(r)
            guard r.canPause, r.verified == 1, let old = r.token else { fatalError("pause unavailable") }
            r.pause()
            precondition(r.phase == .paused && r.token == nil && !r.editable && r.released)
            r.approve(old)
            r.begin()
            precondition(r.phase == .paused)
            if mode == "hard-stop" { r.stop() }
            if mode == "different" { source = UUID() }
            if mode == "moved" { regions.removeAll { $0.label == .search } }
            if mode == "expired" { now += 11 }
            advance(r)
            r.begin()
            if mode == "lost-after-resume" { regions.removeAll { $0.label == .details } }
            advance(r)
            r.approve(old)
            precondition(r.completed == 1 && r.released)
            if mode != "resume" {
                precondition(!r.active && r.token == nil && !r.canBegin, mode)
                continue
            }
            precondition(r.phase == .review && r.token != old)
            for i in 2...3 {
                r.approve(r.token!)
                try await settle(r)
                advance(r)
                precondition(r.completed == i && r.released)
            }
            precondition(r.phase == .complete && r.evidence.map { $0.id } == [1,2,3])
        }
        print("PASS verified-prefix resume without replay and five stop/invalidation cases")
    }
}
