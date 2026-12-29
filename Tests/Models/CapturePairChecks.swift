import Foundation
import CoreGraphics
import ImageIO

private actor MockPeer: OfflinePairReceiver {
    var calls = 0
    var pending: CheckedContinuation<Void, Never>?
    let hold: Bool
    let prompt: Int
    init(hold: Bool = false, prompt: Int = 300) {
        self.hold = hold
        self.prompt = prompt
    }
    func release() { pending?.resume(); pending = nil }

    func post(_ payload: Data) async throws -> Data {
        calls += 1
        let body = try JSONSerialization.jsonObject(with: payload) as! [String:Any]
        let messages = body["messages"] as! [[String:Any]]
        let blocks = messages[0]["content"] as! [[String:Any]]
        let url = (blocks[1]["image_url"] as! [String:String])["url"]!
        let bytes = Data(base64Encoded: String(url.split(separator: ",")[1]))!
        let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(bytes as CFData, nil)!, 0, nil)!
        precondition(image.width == 640 && image.height == 360)
        let ctx = bitmap()
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 128, height: 64))
        let red = ctx.data!.assumingMemoryBound(to: UInt8.self)[32 * 4] > 200
        precondition(red == (calls == 1))
        if hold { await withCheckedContinuation { pending = $0 } }
        let result = red ? #"{"left":"red","right":"blue"}"# : #"{"left":"blue","right":"red"}"#
        return try JSONSerialization.data(withJSONObject: [
            "model":"deepseek-flash", "choices":[["index":0,"finish_reason":"stop",
            "message":["role":"assistant","content":result]]],
            "usage":["prompt_tokens":prompt,"completion_tokens":10,"total_tokens":prompt + 10]])
    }
}

@main @MainActor enum CapturePairChecks {
    static func main() async throws {
        let epoch = UUID()
        let target = "window:7:8"
        func snapshot(_ red: Bool = true, id: String = "window:7:8", source: UUID? = nil,
                      age: Double = 0, active: Bool = true) -> SyntheticPairFeed.Snapshot? {
            let ctx = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 2560,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            for i in 0...1 {
                let r = (i == 0) == red
                ctx.setFillColor(red: r ? 1 : 0, green: 0, blue: r ? 0 : 1, alpha: 1)
                ctx.fill(CGRect(x: 320*i, y: 0, width: 320, height: 360))
            }
            return .init(running: true, helperActive: active, helperID: target, selectedID: id,
                         epoch: source ?? epoch, image: ctx.makeImage()!,
                         timestamp: Date().addingTimeInterval(-age),
                         arrival: ProcessInfo.processInfo.systemUptime - age)
        }
        var live = snapshot()
        func feed() -> SyntheticPairFeed? { SyntheticPairFeed { live } }
        precondition(snapshot(id: "display:1") == nil && snapshot(id: "window:7:9") == nil)
        precondition(snapshot(active: false) == nil)
        live = snapshot(age: 3)
        precondition(feed() == nil)
        live = snapshot()
        let slot = PairReviewSlot()
        let presentation = PairPresentation()
        presentation.open(diagnostics: false) { fatalError("default home requested a source") }
        precondition(presentation.sheet == nil && !presentation.unavailable)
        presentation.open(diagnostics: true) { nil }
        precondition(presentation.sheet == nil && presentation.unavailable)
        func openReview() -> PairReview {
            presentation.open(diagnostics: true) { slot.replace { live } }
            return presentation.sheet!
        }
        let replaced = openReview()
        replaced.freeze()
        guard case let .review(replacedID) = replaced.state else { fatalError() }
        let local = openReview()
        precondition(!presentation.unavailable && !local.cloudEnabled && local.source == target)
        precondition(replaced.preview == nil && replaced.state == .stopped)
        local.freeze()
        guard case let .review(firstID) = local.state else { fatalError() }
        await local.confirm(replacedID)
        precondition(local.state == .review(firstID) && local.attempts == 0)
        live = snapshot(false)
        await local.confirm(firstID)
        precondition(local.feedback == ["第1帧 · 左红右蓝"] && local.preview == nil)
        precondition(!local.canFreeze && local.state == .waiting)
        try await Task.sleep(nanoseconds: 2_020_000_000)
        live = snapshot(false)
        local.freeze()
        guard case let .review(secondID) = local.state else { fatalError() }
        await local.confirm(secondID)
        precondition(local.state == .complete && local.verified == 2 && local.attempts == 2)
        precondition(local.feedback.last == "第2帧 · 左蓝右红" && local.estimate == 0)
        let closed = openReview()
        closed.freeze()
        presentation.sheet = nil
        precondition(closed.state == .stopped && closed.preview == nil)
        let interrupted = openReview()
        interrupted.freeze()
        slot.revoke()
        precondition(interrupted.state == .stopped && interrupted.preview == nil)
        presentation.close()
        print("PASS diagnostics-only sheet, unavailable source, local frozen colors 2/2, replacement, dismiss and capture revoke")
        live = snapshot()
        let denied = MockPeer()
        let previous = PairReview(feed: slot.replace { live }!, peer: denied)
        previous.freeze()
        guard case let .review(old) = previous.state else { fatalError() }
        let next = PairReview(feed: slot.replace { live }!, peer: denied)
        precondition(previous.state == .stopped && previous.preview == nil)
        next.freeze()
        await previous.confirm(old)
        await next.confirm(old)
        guard case let .review(current) = next.state else { fatalError() }
        slot.revoke()
        precondition(next.preview == nil && next.state == .stopped)
        await next.confirm(current)
        let zero = await denied.calls
        precondition(zero == 0 && !next.cloudEnabled && next.attempts == 0)
        live = snapshot(age: 1.8)
        let expiry = PairReview(feed: feed()!, peer: denied)
        expiry.freeze()
        try await Task.sleep(nanoseconds: 250_000_000)
        live = snapshot()
        expiry.refresh()
        precondition(expiry.state == .stopped && expiry.preview == nil && expiry.attempts == 0)
        let excessive = MockPeer(prompt: 2000)
        let costly = PairReview(feed: feed()!, peer: excessive)
        costly.freeze()
        guard case let .review(expensive) = costly.state else { fatalError() }
        await costly.confirm(expensive)
        await costly.confirm(expensive)
        let single = await excessive.calls
        precondition(single == 1 && costly.attempts == 1 && costly.verified == 0 && costly.state == .stopped)
        print("PASS replacement, synchronous stop, frozen-frame expiry, excess usage, offline default")
        live = snapshot()
        let normal = MockPeer()
        let trial = PairReview(feed: feed()!, peer: normal)
        trial.freeze()
        guard case let .review(a) = trial.state else { fatalError() }
        await trial.confirm(UUID())
        precondition(trial.state == .review(a))
        live = snapshot(false)
        await trial.confirm(a)
        precondition(trial.state == .waiting && trial.preview == nil)
        trial.freeze()
        precondition(trial.state == .waiting)
        try await Task.sleep(nanoseconds: 2_020_000_000)
        live = snapshot(false)
        trial.freeze()
        guard case let .review(b) = trial.state else { fatalError() }
        await trial.confirm(a)
        precondition(trial.state == .review(b))
        await trial.confirm(b)
        trial.freeze()
        let calls = await normal.calls
        precondition(calls == 2 && trial.state == .complete && trial.verified == 2 && trial.preview == nil)
        print("PASS 640x360 frozen preview identity, stale grant, cooldown, 2/2 receipts and terminal cap")
        precondition(trial.attempts == 2 && abs(trial.estimate - 0.000204) < 0.000000001)
        precondition(trial.message == "两帧均已验证" && !trial.canFreeze)
        for fault in 0...2 {
            live = snapshot()
            let peer = MockPeer(hold: true)
            let run = PairReview(feed: slot.replace { live }!, peer: peer)
            run.freeze()
            guard case let .review(id) = run.state else { fatalError() }
            if fault == 0 { live = nil }
            let job = Task { await run.confirm(id) }
            if fault > 0 {
                for _ in 0..<500 {
                    if await peer.pending != nil { break }
                    try await Task.sleep(nanoseconds: 5_000_000)
                }
                let blocked = await peer.pending != nil
                precondition(blocked)
                if fault == 1 { live = snapshot(source: UUID()) } else {
                    slot.revoke()
                    precondition(run.state == .stopped && run.preview == nil)
                }
                await peer.release()
            }
            await job.value
            let count = await peer.calls
            precondition(count == (fault == 0 ? 0 : 1))
            precondition(run.verified == 0 && run.state == .stopped && run.preview == nil)
        }
        print("PASS inactive/wrong/stale source, loss before send, epoch change and stop during reply")
    }
}
