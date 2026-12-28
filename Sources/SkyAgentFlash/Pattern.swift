import CoreGraphics
import Foundation
import ImageIO
import SkyAgentModels

enum Pattern {
    static func fixture() throws -> Data {
        let data = NSMutableData()
        guard let context = CGContext(data: nil, width: 128, height: 64, bitsPerComponent: 8,
                                      bytesPerRow: 512, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let target = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)
        else { throw ModelError.unsupported }
        context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 64, y: 0, width: 64, height: 64))
        guard let image = context.makeImage() else { throw ModelError.unsupported }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw ModelError.unsupported }
        return data as Data
    }
}
