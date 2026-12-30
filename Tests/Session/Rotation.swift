import AppKit

@main @MainActor enum Rotation {
    static func main() throws {
        let rect = CGRect(x: 0, y: 0, width: 960, height: 540)
        let filter = PrivacyFilter(masked: [CGRect(x: 0, y: 0.5, width: 1, height: 0.5)])
        let reader = VisionReader()
        for scale in [1, 2] {
            for shift in 0..<3 {
                let backing = context(scale)
                backing.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
                let previous = NSGraphicsContext.current
                NSGraphicsContext.current = NSGraphicsContext(cgContext: backing, flipped: false)
                WorkspacePattern.draw(in: rect, tick: shift * 2400)
                NSGraphicsContext.current = previous
                let output = context(1)
                output.draw(backing.makeImage()!, in: rect)
                let safe = filter.redact(output.makeImage()!)!
                let regions = try reader.read(safe).compactMap {
                    WorkspaceReading.Region(text: $0.text, bounds: $0.bounds, confidence: $0.confidence)
                }
                let reading = WorkspaceReading(source: UUID(), sequence: 1, timestamp: Date(),
                                               losses: 0, regions: regions)
                let labels: [WorkspaceReading.Label] = [.search, .filter, .details]
                for (i, label) in labels.enumerated() {
                    let column = (i + shift) % 3
                    guard let box = reading.target(label),
                          Int(box.midX * 3) == column, box.maxY < 0.5 else {
                        fatalError("Rejected or misplaced \(label) at scale \(scale), rotation \(shift)")
                    }
                }
                print("PASS scale=\(scale) rotation=\(shift) targets=3/3")
            }
        }
    }

    static func context(_ scale: Int) -> CGContext {
        CGContext(data: nil, width: 960 * scale, height: 540 * scale, bitsPerComponent: 8,
                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }
}
