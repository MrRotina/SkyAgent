import AppKit

/// Shared by the dedicated window and the offscreen Vision regression.
enum WorkspacePattern {
    static func draw(in bounds: CGRect, tick: Int) {
        NSColor.white.setFill()
        bounds.fill()
        let shift = (tick / 2400) % 3
        let font = NSFont.monospacedSystemFont(ofSize: 52, weight: .bold)
        for (i, title) in ["SEARCH", "FILTER", "DETAILS"].enumerated() {
            let x = 36 + 310 * ((i + shift) % 3)
            (title as NSString).draw(at: NSPoint(x: x, y: 370),
                withAttributes: [.font: font, .foregroundColor: NSColor.black])
        }
        NSColor.systemBlue.setFill()
        NSRect(x: tick % 850, y: 12, width: 80, height: 18).fill()
    }
}
