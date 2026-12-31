import Foundation
import CoreGraphics
@testable import SkyAgentFlashKit

private actor Receiver: FlashTransport, FlashStepAdvisor {
    var images = [String]()
    var count: Int { images.count }
    func decide(_ query: WorkbenchQuery, credential: String) async throws -> WorkbenchApproval {
        precondition(credential == "test-only")
        return try await WorkbenchFlash(query, transport: self).run()
    }
    func post(_ payload: Data) async throws -> Data {
        let json = try JSONSerialization.jsonObject(with: payload) as! [String:Any]
        let message = (json["messages"] as! [[String:Any]])[0]
        let parts = message["content"] as! [[String:Any]]
        let text = parts[0]["text"] as! String
        let url = (parts[1]["image_url"] as! [String:String])["url"]!
        precondition(url.hasPrefix("data:image/png;base64,iVBOR") && !text.contains("REPORT"))
        precondition(!String(decoding: payload, as: UTF8.self).contains("test-only"))
        let ticket = String(text.components(separatedBy: "\"review\":\"")[1].prefix(36))
        precondition(UUID(uuidString: ticket) != nil && json["stream"] as? Bool == false)
        if count == 1 {
            precondition(images.first != url && text.contains("Verified steps: 1") && text.contains("scroll 2"))
        } else { precondition(text.contains("Verified steps: 0") && text.contains("click")) }
        images.append(url)
        let answer = count == 4 ? "invalid" : ticket
        if count == 3 { try? await Task.sleep(nanoseconds: 120_000_000) }
        return try JSONSerialization.data(withJSONObject: [
            "model":"deepseek-flash", "usage":["prompt_tokens":400,"completion_tokens":32,"total_tokens":432],
            "choices":[["index":0,"finish_reason":"stop","message":["role":"assistant",
                "content":"{\"review\":\"\(answer):propose\"}"]]]])
    }
}

@main @MainActor enum FlashSteps {
    static func main() async throws {
        var now = 1.0, seq = 1, source = UUID()
        let date = { Date(timeIntervalSince1970: now) }
        let window = WorkspaceReading.Window(pid: 99, number: 22, bounds: CGRect(x:30,y:35,width:960,height:540))!
        let feed: WindowQuery.Feed = { q in
            let labels: [(String,CGRect,Float)] = [("REPORT", CGRect(x:0.1,y:0.1,width:0.2,height:0.1),1)]
            return WorkspaceReading(source: source, sequence: seq, timestamp: date(), losses: 0,
                                    window: window, regions: q.regions(labels)!)
        }
        let image: WorkbenchImage = { offer in
            let ctx = CGContext(data:nil,width:960,height:540,bitsPerComponent:8,bytesPerRow:0,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(gray:CGFloat(offer.observation % 10)/10, alpha:1)
            ctx.fill(CGRect(x:0,y:0,width:960,height:540))
            return ctx.makeImage()
        }
        let receiver = Receiver()
        func advance(_ r: WorkspaceReview) { now += 0.54; seq += 1; r.poll() }
        func settle(_ r: WorkspaceReview) async throws {
            for _ in 0..<500 {
                r.poll()
                if !r.draining && !r.deciding && r.phase != .planning && r.phase != .pending { return }
                try await Task.sleep(nanoseconds:1_000_000)
            }
            fatalError(r.message)
        }
        func start(_ two: Bool = false) async throws -> WorkspaceReview {
            var home = TaskHome()
            home.input = "点击「REPORT」" + (two ? "滚动2行" : "")
            home.planFlash(image:nil,resolve:nil)
            precondition(home.request == nil)
            home.planFlash(image:image,resolve:nil)
            let item = home.request!
            let r = WorkspaceReview(item.text,feed:{nil},windowFeed:feed,stepImage:item.stepImage,
                                    taskID:item.id,clock:{now},date:date)
            r.begin(); advance(r); try await settle(r)
            precondition(r.token == nil && r.adviceCount == 0)
            return r
        }
        func send(_ r: WorkspaceReview) {
            guard let id = r.flashApproval else { fatalError(r.message) }
            r.freeze(id)
            guard let offer = r.frozen?.offer else { fatalError(r.message) }
            r.submitFlash(receiver,approval:id,ticket:UUID(),credential:"test-only")
            precondition(r.token == nil && !r.deciding)
            r.submitFlash(receiver,approval:id,ticket:offer.ticket,credential:"test-only")
            r.submitFlash(receiver,approval:id,ticket:offer.ticket,credential:"test-only")
        }
        let stale = try await start()
        stale.freeze(stale.flashApproval!)
        advance(stale); advance(stale)
        precondition(stale.frozen == nil)
        stale.freeze(stale.flashApproval!)
        source = UUID()
        stale.poll()
        precondition(!stale.active && stale.slots == 4 && stale.frozen == nil)
        let r = try await start(true)
        for i in 0..<2 {
            if i == 1 {
                r.freeze(r.flashApproval!)
                precondition(r.frozen == nil)
                try await Task.sleep(nanoseconds:2_010_000_000)
            }
            send(r)
            try await settle(r)
            guard let id = r.token else { fatalError(r.message) }
            precondition(r.completed == i && r.adviceCount == i+1)
            r.approve(id); try await settle(r)
            precondition(r.phase == .checking && r.flashApproval == nil)
            advance(r)
        }
        precondition(r.phase == .complete && r.completed == 2 && r.adviceTokens == 864 && r.slots == 2)
        print("PASS Home two fresh PNGs, manual grants, cooldown, source/expiry, approvals and receipts")
        try await Task.sleep(nanoseconds:2_010_000_000)
        let late = try await start()
        send(late)
        for _ in 0..<300 {
            if await receiver.count == 3 { break }
            try await Task.sleep(nanoseconds:1_000_000)
        }
        late.stop()
        try await Task.sleep(nanoseconds:2_010_000_000)
        precondition(late.token == nil && late.phase == .stopped && late.slots == 1)
        let invalid = try await start()
        send(invalid); try await settle(invalid)
        let empty = try await start()
        let calls = await receiver.count
        precondition(invalid.phase == .failed && invalid.token == nil && calls == 4)
        precondition(empty.slots == 0 && empty.phase == .failed && empty.flashApproval == nil)
        print("PASS stop, invalid ticket, no retries, shared budget survives task replacement")
    }
}
