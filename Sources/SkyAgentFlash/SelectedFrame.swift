import CoreGraphics
import Foundation
import ImageIO
import SkyAgentModels

import SkyAgentPerception

struct SelectedFrame: Sendable {
    let id = UUID()
    let redFirst: Bool?
    let png: Data
    let timestamp: Date
    let source: String
    let localRegions: [TextRegion]
    let cloudSizeOK: Bool

    init(image: CGImage, timestamp: Date, source: String, synthetic: Bool) throws {
        guard !source.isEmpty, image.width > 0, image.height > 0,
              image.width <= 8192, image.height <= 8192 else { throw ModelError.forbidden }
        if synthetic {
            redFirst = try Self.checkColors(image)
        } else { redFirst = nil }
        localRegions = try WindowAnalysis.read(image)
        try Task.checkCancellation()
        let encoded = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(encoded, "public.png" as CFString, 1, nil)
        else { throw ModelError.unsupported }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw ModelError.invalidResponse }
        self.timestamp = timestamp
        self.source = source
        png = encoded as Data
        cloudSizeOK = image.width * image.height <= 1_024_000 && png.count <= 4_194_304
        guard preview != nil else { throw ModelError.invalidResponse }
    }

    fileprivate static func checkColors(_ image: CGImage) throws -> Bool {
        #if FLASH_PAIR_FIXTURE
        guard image.width == 128, image.height == 64 else { throw ModelError.forbidden }
        #else
        guard [640,960].contains(image.width), image.height * 16 == image.width * 9 else {
            throw ModelError.forbidden
        }
        #endif
        guard
              let top = image.cropping(to: CGRect(x: 0, y: 0, width: image.width, height: image.height / 2)),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 8, height: 4, bitsPerComponent: 8, bytesPerRow: 32,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let raw = context.data else { throw ModelError.forbidden }
        context.interpolationQuality = .none
        context.draw(top, in: CGRect(x: 0, y: 0, width: 8, height: 4))
        let bytes = raw.assumingMemoryBound(to: UInt8.self)
        // ScreenCaptureKit may blend the window edges with shadows. Check
        // interior color dominance after color management, never alter the PNG.
        let first = bytes[9 * 4] > bytes[9 * 4 + 2]
        for i in [9, 10, 13, 14, 17, 18, 21, 22] {
            let j = 4 * i
            let red = (i % 8 < 4) == first
            let primary = Int(bytes[j + (red ? 0 : 2)])
            let other = max(Int(bytes[j + 1]), Int(bytes[j + (red ? 2 : 0)]))
            guard bytes[j + 3] == 255, primary > 180, primary - other >= 120
            else { throw ModelError.forbidden }
        }
        return first
    }

    var preview: CGImage? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

/// Local color sampling only. No OCR, PNG encoding or transport.
public enum SyntheticPatternCheck {
    public static func redOnLeft(_ image: CGImage) throws -> Bool {
        try SelectedFrame.checkColors(image)
    }
}
