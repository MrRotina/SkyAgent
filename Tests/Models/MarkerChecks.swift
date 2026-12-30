import Foundation
import CoreGraphics

@main @MainActor enum MarkerChecks {
    static func picture(_ redLeft: Bool, width: Int = 640) -> CGImage {
        let height = width * 9 / 16
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in 0...1 {
            let red = (i == 0) == redLeft
            ctx.setFillColor(red: red ? 1 : 0, green: 0, blue: red ? 0 : 1, alpha: 1)
            ctx.fill(CGRect(x: i * width / 2, y: 0, width: width / 2, height: height))
        }
        return ctx.makeImage()!
    }

    static func main() async throws {
        let stream = MarkerStream()
        let original = picture(false)
        var source = UUID(), loss: UInt64 = 7
        var active = true
        func snapshot(_ image: CGImage) -> MarkerStream.Snapshot? {
            .init(running: active, helperActive: true, helperID: "window:1", selectedID: "window:1",
                  epoch: source, image: image, timestamp: Date(), arrival: ProcessInfo.processInfo.systemUptime)
        }
        var value = snapshot(original)
        func bind() -> MarkerLease? { stream.bind(read: { value }, losses: { loss }) }
        func drain(_ item: ProposalReview) async {
            for _ in 0..<1000 {
                if !item.draining { return }
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            fatalError("worker remained active")
        }
        let goal = "visual scroll blue 3"
        let lease = bind()!
        let review = lease.stage(goal) { x, y, lines in
            precondition(x == 79 && y == 79 && lines == 3)
        }!
        precondition(lease.stage(goal) { _,_,_ in } == nil)
        for step in 1...2 {
            let id = review.token!
            precondition(!review.advance(id) && review.confirm(id))
            for _ in 0..<5 {
                try await Task.sleep(nanoseconds: 110_000_000)
                value = snapshot(original)
                stream.poll()
            }
            precondition(review.advance(id))
            await drain(review)
            review.refresh()
            precondition(review.receipts.count == step && review.released)
        }
        precondition(review.phase == .complete)
        print("PASS image to plan, ten preview updates, one grant and two confirmed memory receipts")
        for fault in ["loss", "switch", "stop", "replace", "flip", "resize", "late", "queued", "gone"] {
            active = true
            value = snapshot(original)
            let item = bind()!.stage(goal) { _,_,_ in }!
            let token = item.token!
            precondition(item.confirm(token))
            if fault == "late" || fault == "queued" {
                precondition(item.advance(token))
                if fault == "late" { await drain(item) }
                loss += 1
            } else {
                switch fault {
                case "loss": loss += 1
                case "switch": source = UUID(); value = snapshot(original)
                case "stop": stream.stop()
                case "replace": _ = bind()
                case "flip": value = snapshot(picture(true)); stream.poll()
                case "resize": value = snapshot(picture(false, width: 960)); stream.poll()
                default: active = false; value = snapshot(original)
                }
                precondition(!item.advance(token))
            }
            await drain(item)
            item.refresh()
            precondition(item.phase == .stopped && item.released && item.receipts.isEmpty && !item.confirm(token))
        }
        print("PASS nine lifecycle faults including loss while queued and after worker completion")
    }
}
