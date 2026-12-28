import Foundation
import CoreGraphics

func pipelineChecks() throws {
    let image = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8,
        bytesPerRow: 400, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
    let entered = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let old = PerceptionPipeline(rate: 10, masked: []) { _ in
        entered.signal()
        _ = release.wait(timeout: .now() + 5)
        return []
    }
    old.offer(image, timestamp: Date(), arrival: 1)
    precondition(entered.wait(timeout: .now() + 3) == .success)
    let start = ProcessInfo.processInfo.systemUptime
    for i in 2...1001 { old.offer(image, timestamp: Date(), arrival: Double(i)) }
    precondition(old.snapshot().replaced == 999 && old.snapshot().completed == 0)
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    precondition(elapsed < 1)
    old.cancel()
    release.signal()
    let stamp = Date()
    let current = PerceptionPipeline(rate: 2, masked: []) { _ in
        [TextRegion(text: "SECRET", bounds: CGRect(x: 0, y: 0, width: 1, height: 1), confidence: 1)]
    }
    current.offer(image, timestamp: stamp, arrival: start)
    current.offer(image, timestamp: Date(), arrival: start + 0.1)
    for _ in 0..<300 where current.snapshot().completed == 0 { Thread.sleep(forTimeInterval: 0.01) }
    let value = current.snapshot()
    precondition(value.completed == 1 && value.observation?.timestamp == stamp)
    precondition(value.observation?.elements.isEmpty == true && old.snapshot().observation == nil)
    current.cancel()
    precondition(current.snapshot().observation == nil)
    print("PASS blocked worker 1000 offers ms=\(elapsed * 1000) replaced=999, timestamp, cancellation, isolation")
}
