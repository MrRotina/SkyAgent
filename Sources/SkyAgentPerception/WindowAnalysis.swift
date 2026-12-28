import CoreGraphics

/// Manual local read of the frozen window in original capture coordinates.
/// Separate from the existing M2 filtered pipeline. Never serialized for upload.
public enum WindowAnalysis {
    public static func read(_ image: CGImage) throws -> [TextRegion] {
        try VisionReader().read(image)
    }
}
