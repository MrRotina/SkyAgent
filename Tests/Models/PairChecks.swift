import CoreGraphics
import Foundation
import ImageIO
import SkyAgentModels

// This test executable only accepts its own in-memory receiver.
private actor Receiver: FlashTransport {
    enum Mode { case normal, transient, late }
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
            "usage":["prompt_tokens":256,"completion_tokens":12,"total_tokens":268]])
    }
}

private func bitmap() -> CGContext {
    CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8, bytesPerRow: 512,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

@MainActor private final class Pair {
    let epoch = UUID()
    lazy var bridge = FrameBridge(epoch: epoch)
    let peer: Receiver
    var attempts = 0, accepted = 0
    var stopped = false
    var next = 0.0
    var job: Task<Bool, Never>?
    init(_ mode: Receiver.Mode) { peer = Receiver(mode) }

    func offer(redFirst: Bool) -> UUID {
        let ctx = bitmap()
        for i in 0...1 {
            let red = (i == 0) == redFirst
            ctx.setFillColor(red: red ? 1 : 0, green: 0, blue: red ? 0 : 1, alpha: 1)
            ctx.fill(CGRect(x: i * 64, y: 0, width: 64, height: 64))
        }
        let frame = FrameBridge.Frame(image: ctx.makeImage()!,
            reading: SyntheticReading(epoch: epoch, timestamp: Date(), changes: 2),
            generation: bridge.generation)
        precondition(bridge.offer(frame))
        return frame.id
    }

    func stop() {
        stopped = true
        bridge.stop()
        job?.cancel()
    }

    func send(_ id: UUID) async -> Bool {
        guard !stopped, job == nil, attempts < 2, ProcessInfo.processInfo.systemUptime >= next,
              let (image, sample) = bridge.take(approved: id) else { return false }
        attempts += 1
        let worker = Task { @MainActor () -> Bool in
            do {
                let frame = try SelectedFrame(image: image, timestamp: sample.timestamp,
                                              source: "Synthetic", synthetic: true)
                guard !stopped, sample.epoch == epoch, sample.generation == bridge.generation,
                      (0...2).contains(Date().timeIntervalSince(sample.timestamp)) else { return false }
                let flash = Flash(transport: peer, consent: .image, budgetUSD: 0.0004, sample: frame)
                let router = ModelRouter(provider: flash, cloudEnabled: true, cloudFixture: .image,
                                         windowGrant: frame.id, budget: 1, timeoutMS: 2000, retries: 0)
                let response = try await router.run(ModelRequest(context: .image, scope: .confirmedWindow(frame.id)))
                let usage = await router.usage()
                let tokens = await flash.usage
                guard usage.attempts == 1, usage.retries == 0, tokens?.total_tokens == 268,
                      response.confidence == 1, !stopped, !Task.isCancelled else { return false }
                return bridge.finish(sample)
            } catch { return false }
        }
        job = worker
        let ok = await worker.value
        job = nil
        guard ok, !stopped else { stop(); return false }
        accepted += 1
        next = ProcessInfo.processInfo.systemUptime + 2
        return true
    }
}

@main @MainActor enum PairChecks {
    static func main() async throws {
        let pair = Pair(.normal)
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
        let fault = Pair(.transient)
        let result = await fault.send(fault.offer(redFirst: true))
        let calls = await fault.peer.starts.count
        precondition(!result && calls == 1 && fault.stopped)
        let late = Pair(.late)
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
