import Foundation
import ImageIO
import SkyAgentModels

private actor Peer: FlashTransport {
    enum Mode: CaseIterable { case good, malformed, tool, over, transient, late }
    let mode: Mode
    let content: String
    var count = 0
    init(_ mode: Mode, _ content: String) { self.mode = mode; self.content = content }
    func post(_ payload: Data) async throws -> Data {
        count += 1
        let object = try JSONSerialization.jsonObject(with: payload) as! [String:Any]
        let messages = object["messages"] as! [[String:Any]]
        let parts = messages[0]["content"] as! [[String:Any]]
        let url = (parts[1]["image_url"] as! [String:String])["url"]!
        let png = Data(base64Encoded: String(url.split(separator:",")[1]))!
        let source = CGImageSourceCreateWithData(png as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        precondition(image.width == 320 && image.height == 160 && parts.count == 2)
        let ctx = CGContext(data:nil, width:320, height:160, bitsPerComponent:8, bytesPerRow:1280,
                            space:CGColorSpaceCreateDeviceRGB(), bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x:0,y:0,width:320,height:160))
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let blue = 80*1280 + 240*4
        precondition(px[blue] == 0 && px[blue+2] == 255 && px[blue-640] == 255)
        precondition(object["max_tokens"] as? Int == 128 && object["model"] as? String == "deepseek-flash")
        if mode == .transient { throw ModelError.transient }
        if mode == .late {
            await withCheckedContinuation { c in
                DispatchQueue.global().asyncAfter(deadline: .now()+0.2) { c.resume() }
            }
        }
        let prompt = mode == .over ? 2000 : 500
        var message = ["role":"assistant","content":mode == .malformed ? "{}" : content]
        if mode == .tool { message["tool_calls"] = "invalid" }
        return try JSONSerialization.data(withJSONObject: [
            "model":"deepseek-flash","choices":[["index":0,"finish_reason":"stop","message":message]],
            "usage":["prompt_tokens":prompt,"completion_tokens":90,"total_tokens":prompt+90]])
    }
}

@main @MainActor enum VisualFlashChecks {
    static func main() async throws {
        let board = BoardTask()
        let frame = VisualFixture(source: board.boardID, time: ProcessInfo.processInfo.systemUptime)
        let input = VisualRequest("visual blue 3 B", frame: frame)!
        let text = #"{"ticket":"\#(input.ticket.uuidString)","actions":[["click",240,80],["scroll",240,80,3],["type","B"],["shiftRight",100]]}"#
        for (from,to) in [(input.ticket.uuidString,"wrong"), ("240","80"), ("240","320"), ("80","160"),
                          ("240","240.0"), ("240,80,3","241,80,3"), ("type","shell"), ("B\"","C\""),
                          ("100","501"), ("3]","9]"), ("{","{\"extra\":1,"), ("{","{\"ticket\":1,"),
                          ("}", "} trailing"), ("[\"type","[\"type\",\"B\"],[\"type")] {
            let bad = text.replacingOccurrences(of: from, with: to)
            precondition(bad != text && (try? VisualFlash.parse(bad, input: input)) == nil)
        }
        print("PASS 14 malformed, stale ticket, wrong pixel and unauthorized action cases")
        for mode in Peer.Mode.allCases where mode != .good {
            let peer = Peer(mode, text)
            let provider = VisualFlash(peer, input: input)
            do {
                try await requestReview(provider, input: input, board: board, deadline: mode == .late ? 100 : 2000)
                fatalError("accepted fault")
            } catch {
                if mode == .late {
                    precondition(error as? ModelError == .timeout)
                    try await Task.sleep(nanoseconds: 300_000_000)
                }
                if mode == .over { precondition(error as? ModelError == .budget) }
            }
            let calls = await peer.count
            precondition(calls == 1 && board.token == nil && board.phase == .idle)
        }
        let peer = Peer(.good, text)
        let provider = VisualFlash(peer, input: input)
        let expired = VisualFixture(source: board.boardID, time: frame.time-11)
        let old = VisualRequest("visual blue 3 B", frame: expired)!
        do { try await requestReview(VisualFlash(peer,input:old),input:old,board:board); fatalError() }
        catch ModelError.timeout {}
        do { try await requestReview(provider,input:input,board:BoardTask()); fatalError() }
        catch ModelError.forbidden {}
        do { try await requestReview(VisualFlash(peer,input:input,budget:0.0004),input:input,board:board); fatalError() }
        catch ModelError.budget {}
        do {
            try await requestReview(provider, input: VisualRequest("visual blue 3 B", frame: frame)!, board: board)
            fatalError()
        } catch ModelError.forbidden {}
        let before = await peer.count
        precondition(before == 0)
        print("PASS source, age, preflight, usage cap, zero retry, tool and late-response rejection")
        try await requestReview(provider, input: input, board: board)
        let id = board.token!
        precondition(board.phase == .review && !board.advance(id) && board.verified.isEmpty)
        board.clear()
        do { try await requestReview(provider, input: input, board: board); fatalError() }
        catch ModelError.budget {}
        let after = await peer.count
        precondition(after == 1 && board.token == nil)
        print("PASS generated PNG, one request, review only, no replay")

        // Reconstruct the accepted values with fresh local identities, never a live grant.
        for fault in ["preflight", "source", "frame", "queued", "replace", "expiry", "failure"] {
            var now = ProcessInfo.processInfo.systemUptime
            let target = BoardTask(clock: { now })
            let image = VisualFixture(source: target.boardID, time: now)
            let request = VisualRequest("visual blue 3 B", frame: image)!
            let stub = Peer(.good, text.replacingOccurrences(of: input.ticket.uuidString,
                                                              with: request.ticket.uuidString))
            let flash = VisualFlash(stub, input: request)
            var live: (UUID, UUID)? = (image.source, image.id)
            if fault == "preflight" {
                do {
                    try await requestReview(flash, input: request, board: target, current: { nil })
                    fatalError()
                } catch ModelError.forbidden {}
                let calls = await stub.count
                precondition(calls == 0)
                continue
            }
            let review = try await requestReview(flash, input: request, board: target, current: { live }, clock: { now })
            let token = review.token!
            precondition(review.source == image.source && review.frame == image.id &&
                         review.ticket == request.ticket && !review.advance(token))
            if fault == "source" {
                live = (UUID(), image.id)
                precondition(!review.confirm(token))
            } else if fault == "replace" {
                precondition(target.replace([.click]) && !review.confirm(token))
            } else {
                precondition(review.confirm(token))
                if fault == "frame" { live = (image.source, UUID()) }
                if fault == "expiry" { now += 11 }
                if fault == "queued" || fault == "failure" {
                    precondition(review.advance(token))
                    live = nil
                    if fault == "queued" { review.refresh() }
                    while review.draining { await Task.yield() }
                    live = (image.source, image.id)
                    review.refresh()
                } else { precondition(!review.advance(token)) }
            }
            live = (image.source, image.id)
            precondition(review.phase == (fault == "failure" ? .failed : .stopped), fault)
            precondition(review.token == nil && review.receipts.isEmpty && review.released &&
                         !review.confirm(token) && !review.advance(token))
        }
        print("PASS review preflight, source, frame, queued revoke, replacement, expiry and executor failure")
    }
}
