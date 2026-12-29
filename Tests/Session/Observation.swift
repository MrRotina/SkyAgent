import Foundation
import CoreGraphics

@main @MainActor enum ObservationCheck {
    static func main() async throws {
        let pipeline = PerceptionPipeline(rate: 5, masked: [CGRect(x: 0, y: 0, width: 1, height: 0.5)])
        defer { pipeline.cancel() }
        let epoch = UUID()
        let context = CGContext(data: nil, width: 640, height: 360, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for n in 0...1 {
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
            context.setFillColor(CGColor(red: 1, green: 0.5, blue: 0, alpha: 1))
            context.fill(CGRect(x: n * 130, y: 0, width: 80, height: 40))
            pipeline.offer(context.makeImage()!, timestamp: Date(), arrival: ProcessInfo.processInfo.systemUptime)
            for _ in 0..<500 {
                if pipeline.snapshot().completed == n + 1 { break }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            precondition(pipeline.snapshot().completed == n + 1)
            if n == 0 { try await Task.sleep(nanoseconds: 210_000_000) }
        }
        let session = Session(provider: OfflineProvider(delayNS: 500_000))
        let begin = DispatchTime.now().uptimeNanoseconds
        session.windowMark {
            guard let reading = pipeline.snapshot().observation else { return nil }
            return SyntheticReading(epoch: epoch, timestamp: reading.timestamp, changes: reading.changedRegions.count)
        }
        await session.awaitPlan()
        let elapsed = DispatchTime.now().uptimeNanoseconds - begin
        precondition(session.phase == .review && !session.next())
        print("Synthetic", session.sourceStatus, "observation-to-review ns", elapsed)
        session.confirm(session.planID)
        while session.next() {
            while session.phase == .pending { try await Task.sleep(nanoseconds: 200_000) }
        }
        precondition(session.phase == .complete && session.evidence.filter { $0.turn.step == .mark }.count == 1)
        print("PASS synthetic pixels, Vision, change detector, typed mock review, one approved memory mark")
    }
}
