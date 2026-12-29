import AppKit

private final class Markers: NSView {
    var phase = 0
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        NSColor.green.setFill()
        for (x, y) in [(40.0,40.0), (bounds.width-40,40), (40,bounds.height-40),
                       (bounds.width-40,bounds.height-40), (bounds.midX,bounds.midY)] {
            CGRect(x: x-10, y: y-10, width: 20, height: 20).fill()
        }
        NSColor.red.setFill()
        CGRect(x: 80 + phase * 32, y: 70, width: 16, height: 16).fill()
    }
}

@main @MainActor enum MarkerChild {
    static func main() {
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.accessory)
        guard let area = NSScreen.main?.visibleFrame, area.width >= 900, area.height >= 550 else { exit(2) }
        let rect = CGRect(x: floor(area.midX)-320, y: floor(area.midY)-180, width: 640, height: 360)
        let w = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        let cover = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 70, height: 70),
                             styleMask: .borderless, backing: .buffered, defer: false)
        w.title = "SkyAgent Synthetic Calibration"
        w.hasShadow = false
        let view = Markers(frame: CGRect(origin: .zero, size: rect.size))
        w.contentView = view
        w.orderFrontRegardless()
        let parent = getppid()
        alarm(40)
        _ = fcntl(STDIN_FILENO, F_SETFL, O_NONBLOCK)
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            Task { @MainActor in
                if getppid() != parent { exit(0) }
                var byte: UInt8 = 0
                let n = read(STDIN_FILENO, &byte, 1)
                if n == 0 { exit(0) }
                guard n == 1 else { return }
                switch byte {
                case 1: break
                case 2: w.setFrameOrigin(CGPoint(x: rect.minX+30, y: rect.minY+20))
                case 3: w.setContentSize(CGSize(width: 800, height: 450))
                case 4:
                    cover.setFrameOrigin(CGPoint(x: w.frame.midX-35, y: w.frame.midY-35))
                    cover.orderFrontRegardless()
                case 5: cover.orderOut(nil)
                default: exit(0)
                }
                view.phase = Int(byte)
                view.display()
                try? await Task.sleep(nanoseconds: 180_000_000)
                let frame = w.convertToScreen(view.convert(view.bounds, to: nil))
                let top = NSWindow.windowNumber(at: CGPoint(x: frame.midX, y: frame.midY), belowWindowWithWindowNumber: 0)
                let expected = byte == 4 ? cover : w
                guard top == expected.windowNumber, w.isVisible, view.bounds.size == w.frame.size else { exit(3) }
                print(byte, w.windowNumber, frame.minX, frame.minY, frame.width, frame.height, w.backingScaleFactor, top == w.windowNumber ? 1 : 0)
                fflush(stdout)
            }
        }
        withExtendedLifetime((w, cover)) { app.run() }
    }
}
