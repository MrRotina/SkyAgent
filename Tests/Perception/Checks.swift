import CoreGraphics
import CoreText
import Foundation

private struct CheckFailure: Error {
    let label: String
}

private func require(_ condition: Bool, _ label: String) throws {
    if !condition { throw CheckFailure(label: label) }
}

// No display, process, file or permission access is required for these fixtures.
private func fixture(changed: Bool = false) throws -> CGImage {
    guard let context = CGContext(data: nil, width: 960, height: 540, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CheckFailure(label: "bitmap context") }
    context.setFillColor(gray: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 960, height: 540))
    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 52, nil)
    for (text, point) in [("SKY ALPHA", CGPoint(x: 40, y: 425)), ("SECRET", CGPoint(x: 650, y: 55))] {
        let line = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font
        ])
        context.textPosition = point
        CTLineDraw(CTLineCreateWithAttributedString(line), context)
    }
    if changed {
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 240))
    }
    guard let image = context.makeImage() else { throw CheckFailure(label: "fixture") }
    return image
}

private func visionChecks(_ image: CGImage) throws {
    let reader = VisionReader()
    let mask = PrivacyFilter(masked: [CGRect(x: 0, y: 0.5, width: 1, height: 0.5)])
    let crossing = TextRegion(text: "ALPHA", bounds: CGRect(x: 0.1, y: 0.45, width: 0.3, height: 0.1),
                              confidence: 1)
    try require(mask.filter([crossing]).isEmpty, "partial mask overlap")
    for _ in 0..<2 {
        let regions = try reader.read(image)
        try require(regions.contains { $0.text.uppercased().contains("ALPHA") &&
            $0.bounds.midX < 0.5 && $0.bounds.midY < 0.5 }, "top left coordinates")
        try require(regions.contains { $0.text.uppercased().contains("SECRET") &&
            $0.bounds.midX > 0.5 && $0.bounds.midY > 0.5 }, "bottom right coordinates")
        try require(regions.allSatisfy { (0...1).contains($0.confidence) && !$0.bounds.isEmpty &&
            CGRect(x: 0, y: 0, width: 1, height: 1).contains($0.bounds) }, "normalized OCR")
        let visible = mask.filter(regions)
        try require(visible.contains { $0.text.uppercased().contains("ALPHA") } &&
                    visible.allSatisfy { $0.bounds.maxY <= 0.5 }, "region mask")
    }
    guard let redacted = mask.redact(image) else { throw CheckFailure(label: "pixel mask") }
    let visible = try reader.read(redacted)
    try require(visible.contains { $0.text.uppercased().contains("ALPHA") } &&
                visible.allSatisfy { $0.bounds.maxY <= 0.5 }, "pre-OCR mask")
}

private func changeChecks(_ image: CGImage) throws {
    var detector = ChangeDetector()
    try require(detector.changes(image).isEmpty, "baseline")
    try require(detector.changes(image).isEmpty, "static")
    let next = try fixture(changed: true)
    let changes = detector.changes(next)
    try require(changes.contains { $0.intersects(CGRect(x: 0, y: 0.6, width: 0.4, height: 0.4)) },
                "lower left change")
    try require(detector.changes(next).isEmpty, "new baseline")
}

private func mockAXChecks() throws {
    let denied = AccessibilityReader(isTrusted: { false }, root: { _ in
        preconditionFailure("denied reader accessed root")
    })
    do {
        _ = try denied.read(pid: 42)
        throw CheckFailure(label: "denied reader succeeded")
    } catch AccessibilityReadError.notTrusted {}
    let reader = AccessibilityReader(isTrusted: { true }, root: { pid in
        AXRoleNode(pid: pid, role: "AXApplication", children: { _ in
            [AXRoleNode(pid: pid, role: "AXButton"),
             AXRoleNode(pid: 43, role: "AXWindow"),
             AXRoleNode(pid: pid, role: "nonstandard")]
        })
    })
    try require(try reader.read(pid: 42) == ["AXApplication", "AXButton", "AXUnknown"], "role scope")
}

private func sensitivityChecks() throws {
    let filter = PrivacyFilter(masked: [])
    let bounds = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.1)
    let items = ["ALPHA", "person@example.com", "password=synthetic123"].map {
        TextRegion(text: $0, bounds: bounds, confidence: 1)
    }
    let text = filter.filter(items).map { $0.text }.joined()
    try require(text.contains("ALPHA") && !text.contains("person@example.com") &&
                !text.contains("synthetic123"), "sensitive content")
}

@main
struct PerceptionChecks {
    static func main() throws {
        let image = try fixture()
        try visionChecks(image)
        print("PASS repeated OCR, coordinates, confidence and masks")
        try sensitivityChecks()
        print("PASS sensitive content")
        try changeChecks(image)
        print("PASS synthetic change and static frames")
        try mockAXChecks()
        print("PASS mock AX denial and scope")
        try pipelineChecks()
        print("PASS pipeline")
    }
}
