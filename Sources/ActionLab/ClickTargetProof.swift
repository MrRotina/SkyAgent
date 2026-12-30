import Foundation
import CoreGraphics

/// The same detector is used before approval and after a fixture receipt.
public enum ClickTargetProof {
    enum Failure: Error { case frame }
    public static func centroid(_ image: CGImage, rect: CGRect, blue: Bool) throws -> CGPoint {
        let w = image.width, h = image.height
        guard w == 640, h == 360, let context = CGContext(data: nil, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.frame }
        context.draw(image, in: CGRect(x: 0,y: 0,width: w,height: h))
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.frame }
        var sum = CGPoint.zero, count = 0
        var left = w, right = 0, top = h, bottom = 0
        for y in 0..<h {
            for x in 0..<w {
                let i = (y*w+x)*4
                // The dedicated fixture has a single saturated colour on black.
                // A partial second marker cannot count as absence of that colour.
                if bytes[i+(blue ? 0 : 2)] > 175, bytes[i+1] < 100, bytes[i+(blue ? 2 : 0)] < 110 {
                    throw Failure.frame
                }
                guard bytes[i+(blue ? 2 : 0)] > 175, bytes[i+1] < 100, bytes[i+(blue ? 0 : 2)] < 110 else { continue }
                guard let hit = ProbeMapping.pixelCenter(x: x, y: y, pixels: CGSize(width: w, height: h), rect: rect)
                else { throw Failure.frame }
                sum.x += hit.x
                sum.y += hit.y
                count += 1
                left = min(left,x)
                right = max(right,x)
                top = min(top,y)
                bottom = max(bottom,y)
            }
        }
        guard (480...650).contains(count), (21...25).contains(right-left), (21...25).contains(bottom-top)
        else { throw Failure.frame }
        return CGPoint(x: sum.x/CGFloat(count), y: sum.y/CGFloat(count))
    }
}

/// One outstanding command on a private fixture pipe. Its process and generation
/// are pinned separately. An ACK never proves a screen change on its own.
public struct ClickTargetProofGate {
    public enum Mode { case simulate, localWindow, native }
    public enum Result: Equatable { case waiting, visual, denied, simulated, verified, uncertain, cancelled }
    let mode: Mode
    let generation: UUID
    let approval: UUID
    let sourceID: String
    let rect: CGRect
    let point: CGPoint
    let submitted: Date
    let sequence: UInt64
    public private(set) var state = Result.waiting
    private var ack: Date?
    private var firstBlue: (sequence: UInt64, captured: Date)?
    public var confirmedFrames: Int { state == .verified ? (mode == .native ? 2 : 1) : (firstBlue == nil ? 0 : 1) }

    public init(mode: Mode, generation: UUID, approval: UUID, sourceID: String, rect: CGRect,
         point: CGPoint, submitted: Date, sequence: UInt64) {
        self.mode = mode
        self.generation = generation
        self.approval = approval
        self.sourceID = sourceID
        self.rect = rect
        self.point = point
        self.submitted = submitted
        self.sequence = sequence
    }

    public mutating func receive(_ line: Data, for ticket: UUID, at now: Date) {
        guard state == .waiting else { return }
        guard approval == ticket, line.count <= 110,
              (0...2).contains(now.timeIntervalSince(submitted)) else { state = .uncertain; return }
        func exact(_ suffix: String) -> Bool {
            let token = mode == .localWindow ? "" : approval.uuidString + " "
            return line == Data((generation.uuidString + " " + token + suffix + "\n").utf8)
        }
        if exact("DENIED 0 0") { state = .denied; return }
        switch mode {
        case .simulate:
            state = exact("SIMULATED 0 0") ? .simulated : .uncertain
        case .localWindow, .native:
            guard exact("MARK 1 1") else { state = .uncertain; return }
            ack = now
            state = .visual
        }
    }

    public mutating func observe(_ image: CGImage, source: String, generation: UUID, sequence: UInt64,
                          captured: Date, now: Date, rect: CGRect) {
        guard state == .visual, let ack = ack else { return }
        guard source == sourceID, generation == self.generation, rect == self.rect,
              (0...3).contains(now.timeIntervalSince(submitted)) else { state = .uncertain; return }
        // The legacy synchronous AppKit fixture draws before writing the ACK.
        // A signed controller must additionally produce a post-ACK frame.
        let watermark = mode == .localWindow ? submitted : ack
        guard sequence > self.sequence, captured > watermark, (0...1).contains(now.timeIntervalSince(captured))
        else { return }
        if let prior = firstBlue, sequence <= prior.sequence || captured <= prior.captured {
            state = .uncertain
            return
        }
        guard let blue = try? ClickTargetProof.centroid(image, rect: rect, blue: true) else {
            // The compositor can still show the old red frame immediately after ACK.
            // Once blue appears, a reversion or ambiguous frame breaks the proof.
            if firstBlue != nil { state = .uncertain }
            return
        }
        guard abs(blue.x - point.x) <= 1, abs(blue.y - point.y) <= 1
        else { state = .uncertain; return }
        if mode == .native && firstBlue == nil {
            firstBlue = (sequence, captured)
            return
        }
        state = .verified
    }

    public mutating func stop() { state = .cancelled }
}
