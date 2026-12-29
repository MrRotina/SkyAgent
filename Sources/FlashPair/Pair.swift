import CoreGraphics
import Foundation
import ImageIO
import SkyAgentModels

func bitmap() -> CGContext {
    CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8, bytesPerRow: 512,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

@MainActor final class Pair<Peer: FlashTransport> {
    let epoch: UUID
    private let valid: @MainActor () -> Bool
    lazy var bridge = FrameBridge(epoch: epoch)
    let peer: Peer
    var attempts = 0, accepted = 0
    var stopped = false
    var next = 0.0
    var job: Task<Bool, Never>?
    private let timeoutMS: Int
    private let allowance: Double
    private(set) var estimate = 0.0
    private(set) var usage: Tokens?
    private(set) var failure: ModelError?
    init(_ peer: Peer, epoch: UUID = UUID(), valid: @escaping @MainActor () -> Bool = { true },
         timeoutMS: Int = 2000, allowance: Double = 0.0008) {
        self.epoch = epoch
        self.valid = valid
        self.peer = peer
        self.timeoutMS = min(2000, timeoutMS)
        self.allowance = allowance.isFinite ? min(0.0008, allowance) : 0
    }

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
        guard !Task.isCancelled, !stopped, job == nil, attempts < 2, ProcessInfo.processInfo.systemUptime >= next,
              let (image, sample) = bridge.take(approved: id) else { return false }
        let cap = 0.0004
        guard allowance.isFinite, Double(attempts + 1) * cap <= allowance else {
            failure = .budget
            stop()
            return false
        }
        usage = nil
        attempts += 1
        let worker = Task { @MainActor () -> Bool in
            do {
                let frame = try SelectedFrame(image: image, timestamp: sample.timestamp,
                                              source: "Synthetic", synthetic: true)
                guard !stopped, valid(), sample.epoch == epoch, sample.generation == bridge.generation,
                      (0...2).contains(Date().timeIntervalSince(sample.timestamp)) else { return false }
                let flash = Flash(transport: peer, consent: .image, budgetUSD: cap, sample: frame)
                let router = ModelRouter(provider: flash, cloudEnabled: true, cloudFixture: .image,
                                         windowGrant: frame.id, budget: 1, timeoutMS: timeoutMS, retries: 0)
                let response = try await router.run(ModelRequest(context: .image, scope: .confirmedWindow(frame.id)))
                let counter = await router.usage()
                guard let tokens = await flash.usage, let cost = await flash.estimateUSD,
                      cost.isFinite, cost <= cap, estimate + cost <= allowance else { throw ModelError.budget }
                guard counter.attempts == 1, counter.retries == 0,
                      response.confidence == 1, !stopped, !Task.isCancelled else { return false }
                guard valid(), bridge.finish(sample) else { throw ModelError.timeout }
                usage = tokens
                estimate += cost
                return true
            } catch {
                if !stopped { failure = error as? ModelError ?? .transport }
                return false
            }
        }
        job = worker
        let ok = await withTaskCancellationHandler(operation: { await worker.value },
                                                   onCancel: { worker.cancel() })
        job = nil
        guard ok, !stopped, !Task.isCancelled, valid() else { stop(); return false }
        accepted += 1
        next = ProcessInfo.processInfo.systemUptime + 2
        return true
    }
}
