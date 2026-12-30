import Foundation
import CoreText
import CoreGraphics

@main @MainActor enum WorkspaceChecks {
    static func wait(_ done: () -> Bool) async throws {
        for _ in 0..<500 {
            if done() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("worker timeout")
    }

    static func main() async throws {
        var now = 1.0
        var source = UUID(), seq = 1, losses: UInt64 = 0
        var x = 0.1
        var attached = true
        var name = "SEARCH"
        let date = { Date(timeIntervalSince1970: now) }
        func frame() -> WorkspaceReading? {
            guard attached else { return nil }
            return WorkspaceReading(source: source, sequence: seq, timestamp: date(), losses: losses,
                regions: [.init(text: name, bounds: CGRect(x: x,y: 0.1,width: 0.2,height: 0.1),confidence: 1)!])
        }
        func fresh(_ review: WorkspaceReview) {
            now += 0.6
            seq += 1
            review.poll()
        }
        func begin(_ goal: String = "点击 搜索 输入 B 选中",
                   planner: @escaping WorkspaceReview.Planner = WorkspacePlan.local) -> WorkspaceReview {
            let review = WorkspaceReview(goal, feed: frame, planner: planner, clock: { now }, date: date)
            review.begin()
            fresh(review)
            return review
        }
        for bad in ["点击 搜索 输入 C", "点击 详情 输入 A", "点击 筛选 滚动 09", "点击 搜索\nnext", "点击 私有"] {
            precondition(WorkspaceGoal(bad) == nil)
        }
        let one = WorkspaceReading.Region(text:"SEARCH", bounds: CGRect(x:0.1,y:0.1,width:0.2,height:0.1),confidence:1)!
        precondition(WorkspaceReading.Region(text:"arbitrary command",bounds:.zero,confidence:1) == nil)
        for regions in [[one, one], [WorkspaceReading.Region(text:"SEARCH",bounds:one.bounds,confidence:0.4)!],
                        [WorkspaceReading.Region(text:"SEARCH",bounds:.zero,confidence:1)!]] {
            precondition(WorkspaceReading(source: source, sequence: 1, timestamp: date(),
                losses: 0, regions: regions).target(.search) == nil)
        }
        let forged = begin(planner: { goal, reading in
            WorkspacePlan(source: reading.source, sequence: reading.sequence, goal: goal, x: 319, y: 0)
        })
        precondition(forged.phase == .failed && forged.token == nil)
        print("PASS strict goal, unknown text, ambiguous, invalid, low confidence and forged point")

        for (label, goal, count) in [("DETAILS","点击 详情",1), ("FILTER","点击 筛选 滚动 3",2), ("SEARCH","点击 搜索 输入 B 选中",3)] {
            name = label
            let model = begin(goal)
            precondition(model.steps.count == count)
            for i in 1...count {
                let token = model.token!
                model.approve(UUID())
                precondition(model.phase == .review)
                model.approve(token)
                try await wait { !model.draining }
                model.poll()
                precondition(model.phase == .checking && model.verified == i-1 && model.released)
                model.poll()
                precondition(model.verified == i-1)
                fresh(model)
                precondition(model.verified == i)
                model.approve(token)
            }
            precondition(model.phase == .complete && model.token == nil)
            print("PASS", label, count, "board receipts paired with later observations")
        }
        for mode in ["move","repeat","paused","stop","lost","gap","source","stale","gone","late","partial","timeout"] {
            x = 0.1
            attached = true
            let r = begin()
            let token = r.token!
            switch mode {
            case "move","repeat":
                x = 0.6
                fresh(r)
                precondition(r.phase == .locating && r.token == nil)
                fresh(r)
                precondition(r.phase == .review && r.replacements == 1 && r.token != token)
                r.approve(token)
                precondition(r.verified == 0 && r.phase == .review)
                if mode == "move" { continue }
                x = 0.2
                fresh(r)
            case "paused":
                r.pause()
                r.begin()
                fresh(r)
                precondition(r.phase == .review && r.token != token)
                continue
            case "stop":
                r.approve(token)
                r.stop()
                try await wait { !r.draining }
            case "lost": losses += 1
            case "gap": seq += 1; fresh(r)
            case "source": source = UUID()
            case "stale": now += 3
            case "gone": attached = false
            case "late","partial":
                r.approve(token)
                try await wait { !r.draining }
                r.poll()
                if mode == "partial" { fresh(r) }
                x = 0.7
                fresh(r)
            default: for _ in 0..<18 { fresh(r) }
            }
            r.poll()
            r.approve(token)
            precondition(!r.active && r.released && r.token == nil && r.verified == (mode == "partial" ? 1 : 0), mode)
        }
        print("PASS twelve interruption, drift, partial receipt and deadline cases")
        try await vision()
    }

    static func vision() async throws {
        let ctx = CGContext(data:nil,width:960,height:540,bitsPerComponent:8,bytesPerRow:3840,
                            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray:1,alpha:1)
        ctx.fill(CGRect(x:0,y:0,width:960,height:540))
        ctx.setFillColor(gray:0,alpha:1)
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString,48,nil)
        for (i,s) in ["SEARCH","FILTER","DETAILS","SECRET"].enumerated() {
            let word = NSAttributedString(string:s,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font])
            ctx.textPosition = CGPoint(x:36+310*(i%3),y:i==3 ? 90 : 380)
            CTLineDraw(CTLineCreateWithAttributedString(word),ctx)
        }
        let image = ctx.makeImage()!
        let worker = PerceptionPipeline(rate:10,masked:[CGRect(x:0,y:0.5,width:1,height:0.5)])
        defer { worker.cancel() }
        let source = UUID()
        let feed: WorkspaceFeed = {
            let snap = worker.snapshot()
            guard let o = snap.observation else { return nil }
            return WorkspaceReading(source:source,sequence:snap.completed,timestamp:o.timestamp,
                losses:UInt64(snap.failures+snap.replaced),regions:o.elements.compactMap {
                    .init(text:$0.text,bounds:$0.bounds,confidence:$0.confidence)
                })
        }
        func observe() async throws {
            let n = worker.snapshot().completed
            try await Task.sleep(nanoseconds: 130_000_000)
            worker.offer(image,timestamp:Date(),arrival:ProcessInfo.processInfo.systemUptime)
            try await wait { worker.snapshot().completed > n }
        }
        try await observe()
        guard let reading = feed(), reading.target(.search) != nil,
              reading.target(.filter) != nil, reading.target(.details) != nil else {
            print("OCR allowed regions:", feed()?.regions.count ?? 0)
            throw NSError(domain:"SyntheticOCR",code:1)
        }
        let review = WorkspaceReview("点击 搜索 输入 A",feed:feed)
        review.begin()
        try await observe()
        review.poll()
        for _ in 0..<2 {
            guard let id = review.token else { fatalError("missing review") }
            review.approve(id)
            try await wait { !review.draining }
            review.poll()
            try await Task.sleep(nanoseconds: 520_000_000)
            try await observe()
            review.poll()
        }
        precondition(review.phase == .complete && review.verified == 2 && review.released)
        print("PASS on-device Vision, generated 960x540 frame, three targets, 2/2 verified local steps")
    }
}
