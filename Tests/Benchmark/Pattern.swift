import AppKit

final class Pattern: NSView {
    var tick = 0
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemIndigo.setFill()
        bounds.fill()
        NSColor.systemOrange.setFill()
        NSRect(x: tick % 880, y: 0, width: 80, height: 540).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 48),
            .foregroundColor: NSColor.black
        ]
        for (label, origin) in [("SKY ALPHA", NSPoint(x: 36, y: 424)),
                                ("SECRET", NSPoint(x: 680, y: 36))] {
            let text = label as NSString
            NSColor.white.setFill()
            NSRect(origin: origin, size: text.size(withAttributes: attributes))
                .insetBy(dx: -12, dy: -8).fill()
            text.draw(at: origin, withAttributes: attributes)
        }
    }
}

@main
struct Generator {
    @MainActor static func main() {
        let app = NSApplication.shared
        let rect = NSRect(x: 20, y: 40, width: 960, height: 540)
        let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
        let view = Pattern(frame: rect)
        window.title = "SkyAgent Synthetic"
        window.contentView = view
        window.orderFrontRegardless()
        let parent = getppid()
        Timer.scheduledTimer(withTimeInterval: 1/60, repeats: true) { _ in
            if getppid() != parent { exit(0) }
            Task { @MainActor in
            view.tick += 5
            view.needsDisplay = true
            }
        }
        withExtendedLifetime(window) { app.run() }
    }
}
