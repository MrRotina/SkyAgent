import CoreGraphics
import Foundation

/// Masks and OCR boxes use normalized coordinates measured from the top left.
struct PrivacyFilter {
    let masked: [CGRect]

    private func valid(_ rect: CGRect) -> Bool {
        rect.width > 0 && rect.height > 0 &&
        rect.origin.x >= 0 && rect.origin.y >= 0 &&
        rect.maxX <= 1 && rect.maxY <= 1 &&
        rect.size.width > 0 && rect.size.height > 0
    }

    /// A nil result must abort analysis. Never retry OCR with the original.
    func redact(_ image: CGImage) -> CGImage? {
        guard masked.allSatisfy(valid) else { return nil }
        guard !masked.isEmpty else { return image }
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let w = CGFloat(width), h = CGFloat(height)
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        context.setShouldAntialias(false)
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        for box in masked {
            // Quartz draws from the lower left. Round outwards to cover edge pixels.
            let pixels = CGRect(x: box.minX * w, y: (1 - box.maxY) * h,
                                width: box.width * w, height: box.height * h)
            context.fill(pixels.integral)
        }
        return context.makeImage()
    }

    /// Conservative local heuristic, not a guarantee that arbitrary text is safe.
    private static let sensitive = try? NSRegularExpression(
        pattern: #"secret|password|passwd|passcode|credential|token|bearer|authorization|(?:api|private|access)[\s_-]*key|密码|密碼|口令|验证码|驗證碼|密钥|金鑰|令牌|@|\b(?:otp|pin|cvv)\b|(?:\d[\s-]*){6,}|(?:sk-|gh[pousr]_|github_pat_|AKIA)|[a-z0-9_+/=-]{24,}"#,
        options: [.caseInsensitive])

    func filter(_ items: [TextRegion]) -> [TextRegion] {
        guard masked.allSatisfy(valid), let rule = Self.sensitive else { return [] }
        return items.filter { item in
            guard valid(item.bounds), !masked.contains(where: { $0.intersects(item.bounds) })
            else { return false }
            let text = item.text.precomposedStringWithCompatibilityMapping
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                rule.firstMatch(in: text, range: range) == nil
        }
    }
}

/// One 64 × 64 thumbnail per session. Input must already be redacted.
struct ChangeDetector {
    private var previous: [UInt8]?
    private var size: CGSize = .zero

    mutating func changes(_ image: CGImage) -> [CGRect] {
        let side = 64, tile = 8
        let dimensions = CGSize(width: image.width, height: image.height)
        guard let context = CGContext(data: nil, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { previous = nil; return [] }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { previous = nil; return [] }
        let pixels = Array(UnsafeRawBufferPointer(start: data, count: side * side * 4))
        defer {
            previous = pixels
            size = dimensions
        }
        guard let old = previous, size == dimensions else { return [] }

        // Bitmap row zero is the top row of the unflipped image.
        var result = [CGRect]()
        let scale = 1 / CGFloat(side)
        for y in stride(from: 0, to: side, by: tile) {
            for x in stride(from: 0, to: side, by: tile) {
                var changed = 0
                for row in y..<(y + tile) {
                    for column in x..<(x + tile) {
                        let index = (row * side + column) * 4
                        if (index..<(index + 3)).contains(where: { abs(Int(pixels[$0]) - Int(old[$0])) >= 20 }) {
                            changed += 1
                        }
                    }
                }
                if changed >= 3 {
                    result.append(CGRect(x: CGFloat(x) * scale, y: CGFloat(y) * scale,
                                         width: CGFloat(tile) * scale, height: CGFloat(tile) * scale))
                }
            }
        }
        return result
    }
}
