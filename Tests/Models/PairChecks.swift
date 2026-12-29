import CoreGraphics
import Foundation
import ImageIO
import SkyAgentModels

// This test executable only accepts its own in-memory receiver.
private actor Receiver: FlashTransport {
    enum Mode { case normal, transient, late, overBudget }
    let mode: Mode
    var starts = [TimeInterval]()
    var colors = [Bool]()
    var returned = false
    var blocked: CheckedContinuation<Void, Never>?
    func release() {
        precondition(blocked != nil)
        blocked?.resume()
        blocked = nil
    }
    init(_ mode: Mode) { self.mode = mode }

    func post(_ payload: Data) async throws -> Data {
        starts.append(ProcessInfo.processInfo.systemUptime)
        let body = try JSONSerialization.jsonObject(with: payload) as! [String:Any]
        let messages = body["messages"] as! [[String:Any]]
        let blocks = messages[0]["content"] as! [[String:Any]]
        let url = (blocks[1]["image_url"] as! [String:String])["url"]!
        let prefix = "data:image/png;base64,"
        precondition(url.hasPrefix(prefix) && blocks.count == 2 && messages.count == 1)
        precondition(body["max_tokens"] as? Int == 48 && body["stream"] as? Bool == false)
        let data = Data(base64Encoded: String(url.dropFirst(prefix.count)))!
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        precondition(image.width == 128 && image.height == 64)
        let ctx = bitmap()
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: 128, height: 64))
        let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let left = 32 * 512 + 32 * 4
        let right = left + 64 * 4
        let red = bytes[left] > 240
        precondition(bytes[left + 2] == (red ? 0 : 255) && bytes[right] == (red ? 0 : 255)
                     && bytes[right + 2] == (red ? 255 : 0))
        colors.append(red)
        if mode == .transient { throw ModelError.transient }
        if mode == .late {
            // Deliberately ignore cancellation in this fake peer.
            await withCheckedContinuation { blocked = $0 }
        }
        let answer = red ? #"{"left":"red","right":"blue"}"# : #"{"left":"blue","right":"red"}"#
        returned = true
        return try JSONSerialization.data(withJSONObject: [
            "model":"deepseek-flash", "choices":[["index":0,"finish_reason":"stop",
            "message":["role":"assistant","content":answer]]],
            "usage":["prompt_tokens":mode == .overBudget ? 2000 : 256,"completion_tokens":12,"total_tokens":mode == .overBudget ? 2012 : 268]])
    }
}

@main @MainActor enum PairChecks {
    static func main() async throws {
        let pair = Pair(Receiver(.normal))
        let a = pair.offer(redFirst: true)
        let wrong = await pair.send(UUID())
        precondition(!wrong && pair.attempts == 0)
        let first = await pair.send(a)
        precondition(first)
        let discarded = pair.offer(redFirst: true)
        let early = await pair.send(discarded)
        precondition(!early && pair.attempts == 1)
        try await Task.sleep(nanoseconds: 2_010_000_000)
        let second = await pair.send(pair.offer(redFirst: false))
        precondition(second && pair.accepted == 2)
        try await Task.sleep(nanoseconds: 2_010_000_000)
        let extra = await pair.send(pair.offer(redFirst: true))
        let times = await pair.peer.starts
        let colors = await pair.peer.colors
        precondition(!extra && times.count == 2 && times[1] - times[0] >= 2 && colors == [true,false])
        pair.stop()
        print("PASS opposite PNGs 2/2, gap ms", Int((times[1]-times[0])*1000), "wrong, early and third blocked")
        let low = Pair(Receiver(.normal), allowance: 0.00039)
        let denied = await low.send(low.offer(redFirst: true))
        let lowCalls = await low.peer.starts.count
        precondition(!denied && lowCalls == 0 && low.failure == .budget)
        let costly = Pair(Receiver(.overBudget))
        let costlyResult = await costly.send(costly.offer(redFirst: true))
        precondition(!costlyResult && costly.failure == .budget && costly.stopped)
        let timeout = Pair(Receiver(.late), timeoutMS: 100)
        let timed = await timeout.send(timeout.offer(redFirst: true))
        precondition(!timed && timeout.failure == .timeout && timeout.stopped)
        await timeout.peer.release()
        for _ in 0..<100 {
            if await timeout.peer.returned { break }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        let cameBack = await timeout.peer.returned
        precondition(cameBack && timeout.accepted == 0 && timeout.usage == nil)
        print("PASS preflight and reported budget, timeout rejected delayed success")
        let fault = Pair(Receiver(.transient))
        let result = await fault.send(fault.offer(redFirst: true))
        let calls = await fault.peer.starts.count
        precondition(!result && calls == 1 && fault.stopped)
        let late = Pair(Receiver(.late))
        let run = Task { await late.send(late.offer(redFirst: false)) }
        for _ in 0..<500 {
            if await late.peer.blocked != nil { break }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        late.stop()
        let heldAtStop = await late.peer.blocked != nil
        precondition(heldAtStop && late.accepted == 0)
        await late.peer.release()
        let success = await run.value
        for _ in 0..<100 {
            if await late.peer.returned { break }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        let returned = await late.peer.returned
        precondition(returned && !success && late.accepted == 0 && late.job == nil)
        print("PASS transient one attempt, late peer returned after stop, zero late publication")
    }
}
