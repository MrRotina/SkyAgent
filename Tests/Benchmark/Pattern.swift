import AppKit

final class Pattern: NSView {
    var tick = 0
    override func draw(_ dirtyRect: NSRect) {
        if CommandLine.arguments.contains("--workspace") {
            NSColor.white.setFill()
            bounds.fill()
            let shift = (tick / 2400) % 3
            for (i, title) in ["SEARCH", "FILTER", "DETAILS"].enumerated() {
                let x = 36 + 310 * ((i + shift) % 3)
                (title as NSString).draw(at: NSPoint(x: x, y: 370),
                    withAttributes: [.font: NSFont.boldSystemFont(ofSize: 48), .foregroundColor: NSColor.black])
            }
            NSColor.systemBlue.setFill()
            NSRect(x: tick % 850, y: 12, width: 80, height: 18).fill()
            return
        }
        if CommandLine.arguments.contains("--bridge") {
            NSColor.white.setFill()
            bounds.fill()
            let first = tick / 600 % 2 == 0
            for left in [true, false] {
                (first == left ? NSColor.red : NSColor.blue).setFill()
                NSRect(x: left ? 0 : 480, y: 270, width: 480, height: 270).fill()
            }
            ("SECRET" as NSString).draw(at: NSPoint(x: 100, y: 80),
                withAttributes: [.font: NSFont.boldSystemFont(ofSize: 60), .foregroundColor: NSColor.black])
            NSColor.orange.setFill()
            NSRect(x: tick % 850, y: 0, width: 80, height: 40).fill()
            return
        }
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
