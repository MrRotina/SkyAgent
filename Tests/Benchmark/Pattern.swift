import AppKit

final class Pattern: NSView {
    var tick = 0
    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemIndigo.setFill()
        bounds.fill()
        NSColor.systemOrange.setFill()
        NSRect(x: tick % 880, y: 0, width: 80, height: 540).fill()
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
