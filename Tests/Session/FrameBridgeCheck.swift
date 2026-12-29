import Foundation
import CoreGraphics

@main @MainActor enum FrameBridgeCheck {
    static func main() {
        let epoch = UUID(), bridge = FrameBridge(epoch: epoch)
        let start = Date().addingTimeInterval(-0.5)
        func frame(_ n: Int, source: UUID? = nil, generation: UUID? = nil) -> FrameBridge.Frame {
            let ctx = CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8,
                bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for x in 0...1 {
                let red = x == n
                ctx.setFillColor(CGColor(red: red ? 1 : 0, green: 0, blue: red ? 0 : 1, alpha: 1))
                ctx.fill(CGRect(x: x * 64, y: 0, width: 64, height: 64))
            }
            return .init(image: ctx.makeImage()!, reading: SyntheticReading(epoch: source ?? epoch,
                timestamp: start.addingTimeInterval(Double(n) / 10), changes: 2),
                generation: generation ?? bridge.generation)
        }
        let a = frame(0), b = frame(1)
        precondition(bridge.offer(a) && bridge.take(approved: b.id) == nil)
        let first = bridge.take(approved: a.id)!
        precondition(first.0 === a.image && first.1.timestamp == a.reading.timestamp)
        precondition(!bridge.offer(frame(1, source: UUID())) && !bridge.offer(frame(1, generation: UUID())))
        precondition(bridge.offer(b) && bridge.take(approved: b.id) == nil)
        precondition(bridge.finish(first.1) && bridge.take(approved: a.id) == nil)
        let second = bridge.take(approved: b.id)!
        precondition(second.0 === b.image && second.1.timestamp == b.reading.timestamp)
        precondition(!bridge.finish(first.1) && bridge.finish(second.1))
        bridge.stop()
        print("PASS two bound images, wrong approval/source/generation and stale completion rejected")
    }
}
