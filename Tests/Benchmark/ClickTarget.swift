import AppKit

private final class FixtureWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class TargetView: NSView {
    let center = CGPoint(x: Int.random(in: 80...560), y: Int.random(in: 60...300))
    var expected: NSEvent?
    var down = 0, up = 0
    var invalid = false
    var marker: CGRect { CGRect(x: center.x-12, y: center.y-12, width: 24, height: 24) }
    override var acceptsFirstResponder: Bool { true }
    override func draw(_ rect: CGRect) {
        NSColor.black.setFill()
        bounds.fill()
        (up == 0 ? NSColor.red : NSColor.blue).setFill()
        marker.fill()
    }
    override func resignFirstResponder() -> Bool {
        invalid = true
        return super.resignFirstResponder()
    }
    override func mouseDown(with event: NSEvent) {
        guard event === expected, down == 0, marker.contains(convert(event.locationInWindow, from: nil)) else {
            invalid = true
            return
        }
        down += 1
    }
    override func mouseUp(with event: NSEvent) {
        guard event === expected, down == 1, up == 0,
              marker.contains(convert(event.locationInWindow, from: nil)) else { invalid = true; return }
        up += 1
        display()
    }
    @objc func revoke(_ note: Notification) { invalid = true }
}

@main @MainActor enum ClickTarget {
    static func main() {
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.accessory)
        guard let area = NSScreen.main?.visibleFrame, area.width > 700, area.height > 400 else { exit(2) }
        let rect = CGRect(x: floor(area.midX)-320, y: floor(area.midY)-180, width: 640, height: 360)
        let w = FixtureWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        w.title = "SkyAgent Synthetic Click"
        w.hasShadow = false
        let view = TargetView(frame: CGRect(origin: .zero, size: rect.size))
        w.contentView = view
        let cover = NSWindow(contentRect: CGRect(x: 0,y: 0,width: 64,height: 64),
                             styleMask: .borderless, backing: .buffered, defer: false)
        let parent = getppid()
        alarm(12)
        DispatchQueue.main.async {
            app.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
            _ = w.makeFirstResponder(view)
            view.display()
        }
        Task { @MainActor in
            try await Task.sleep(nanoseconds: 500_000_000)
            guard app.isActive, w.isKeyWindow, w.firstResponder === view, !view.invalid,
                  w.frame == rect, w.backingScaleFactor == 2 else { exit(3) }
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                         NSWindow.didResignKeyNotification, NSWindow.didChangeBackingPropertiesNotification,
                         NSWindow.didChangeScreenNotification, NSWindow.willCloseNotification] {
                NotificationCenter.default.addObserver(view, selector: #selector(TargetView.revoke(_:)),
                                                       name: name, object: w)
            }
            let generation = UUID().uuidString
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            let number = w.windowNumber
            print(generation, number, Int(rect.minX), Int(rect.minY))
            fflush(stdout)
            _ = fcntl(STDIN_FILENO, F_SETFL, O_NONBLOCK)
            var bytes = [UInt8]()
            while ProcessInfo.processInfo.systemUptime < deadline && getppid() == parent && bytes.count < 160 {
                var byte: UInt8 = 0
                let n = read(STDIN_FILENO, &byte, 1)
                if n == 0 { exit(0) }
                if n < 0 { try await Task.sleep(nanoseconds: 5_000_000); continue }
                if byte != 10 { bytes.append(byte); continue }
                let fields = String(decoding: bytes, as: UTF8.self).split(separator: " ")
                guard fields.count == 6, fields[0] == generation, Int(fields[1]) == number,
                      let stamp = Double(fields[2]), let x = Double(fields[3]), let y = Double(fields[4]),
                      x.isFinite, y.isFinite else { exit(4) }
                let screen = CGPoint(x: x,y: y)
                let local = w.convertPoint(fromScreen: screen)
                let mode = fields[5]
                if CommandLine.arguments.dropFirst().first == "--check-only" {
                    guard mode == "inspect", view.down == 0, view.up == 0, !view.invalid,
                          app.isActive, w.isKeyWindow, w.firstResponder === view,
                          w.windowNumber == number, w.frame == rect, w.backingScaleFactor == 2,
                          (0...1).contains(Date().timeIntervalSince1970 - stamp),
                          abs(local.x - view.center.x) <= 1, abs(local.y - view.center.y) <= 1,
                          NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == number,
                          view.hitTest(local) === view else { exit(10) }
                    print(generation, number, "CHECK", 0, 0)
                    fflush(stdout)
                    bytes.removeAll()
                    continue
                }
                if mode == "cover" {
                    cover.setFrameOrigin(CGPoint(x: x-32, y: y-32))
                    cover.orderFrontRegardless()
                    try await Task.sleep(nanoseconds: 100_000_000)
                } else if mode == "blur" {
                    _ = w.makeFirstResponder(nil)
                } else if mode == "stop" { view.invalid = true }
                if mode == "cover" && NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) != cover.windowNumber { exit(9) }
                if mode == "blur" && w.firstResponder === view { exit(9) }
                @MainActor func valid() -> Bool {
                    !view.invalid && getppid() == parent && ProcessInfo.processInfo.systemUptime < deadline &&
                    (0...1).contains(Date().timeIntervalSince1970 - stamp) && app.isActive && w.isKeyWindow &&
                    w.isVisible && w.firstResponder === view && w.contentView === view &&
                    w.windowNumber == number && w.frame == rect && w.backingScaleFactor == 2 &&
                    abs(local.x - view.center.x) <= 1 && abs(local.y - view.center.y) <= 1 &&
                    NSWindow.windowNumber(at: screen, belowWindowWithWindowNumber: 0) == number &&
                    view.hitTest(local) === view
                }
                if mode != "commit" {
                    guard !valid(), view.down == 0, view.up == 0 else { exit(5) }
                    print(generation, "DENIED", 0, 0)
                } else {
                    // One command only. Events are synchronous, local to this exact window.
                    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                        guard valid(), let event = NSEvent.mouseEvent(with: type, location: local,
                            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: number, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
                        else { exit(6) }
                        view.expected = event
                        w.sendEvent(event)
                        view.expected = nil
                    }
                    guard !view.invalid, view.down == 1, view.up == 1 else { exit(7) }
                    print(generation, "MARK", view.down, view.up)
                }
                fflush(stdout)
                // No second dispatch. Only EOF is expected after the acknowledgement.
                while getppid() == parent && ProcessInfo.processInfo.systemUptime < deadline {
                    if read(STDIN_FILENO, &byte, 1) >= 0 { break }
                    try await Task.sleep(nanoseconds: 50_000_000)
                }
                exit(0)
            }
            exit(8)
        }
        app.run()
    }
}
