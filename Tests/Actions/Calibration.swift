import AppKit

// Read only the fixture's own rendered view. No event creation or AX calls.
@main @MainActor final class Calibration: NSObject, NSApplicationDelegate {
    static func main() {
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.accessory)
        let delegate = Calibration()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            do { try await self.run(); exit(0) }
            catch { print("FAIL", error); exit(1) }
        }
    }

    enum Failure: Error { case focus, move, resize, cover, uncovered, conversion, screens, responder, interruption }

    func settle() async throws { try await Task.sleep(nanoseconds: 180_000_000) }

    func run() async throws {
        let screens = NSScreen.screens.filter { $0.visibleFrame.width >= 550 && $0.visibleFrame.height >= 400 }
        print("screens", NSScreen.screens.count, "eligible", screens.count)
        guard let first = screens.first else { throw Failure.screens }
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 240),
                            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        let cover = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 80),
                             styleMask: [.titled], backing: .buffered, defer: false)
        host.title = "SkyAgent · 只读几何校准"
        cover.title = "遮挡"
        let board = NativeBoard(frame: NSRect(x: 40, y: 40, width: 320, height: 160))
        host.contentView!.addSubview(board)
        defer { cover.orderOut(nil); host.orderOut(nil) }
        func place(_ screen: NSScreen) {
            host.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - 200, y: screen.visibleFrame.midY - 120))
        }
        place(first)
        NSApp.activate(ignoringOtherApps: true)
        host.makeKeyAndOrderFront(nil)
        try await settle()
        guard NSApp.isActive, host.isKeyWindow, host.makeFirstResponder(board) else { throw Failure.focus }
        for screen in screens {
            place(screen)
            try await settle()
            guard host.screen === screen, NSApp.isActive, host.isKeyWindow else { throw Failure.focus }
            for size in [CGSize(width: 320, height: 160), CGSize(width: 288, height: 144)] {
                board.setFrameSize(size)
                try await settle()
                let rect = host.convertToScreen(board.convert(board.bounds, to: nil))
                guard let bitmap = board.bitmapImageRepForCachingDisplay(in: board.bounds) else { throw Failure.conversion }
                board.cacheDisplay(in: board.bounds, to: bitmap)
                let w = bitmap.pixelsWide, h = bitmap.pixelsHigh
                let pixels = CGSize(width: w, height: h)
                var maxError: CGFloat = 0
                for (x,y) in [(0,0), (w-1,0), (0,h-1), (w-1,h-1), (w/2,h/2)] {
                    guard let point = ProbeMapping.pixelCenter(x: x, y: y, pixels: pixels, rect: rect)
                    else { throw Failure.conversion }
                    let view = board.convert(host.convertPoint(fromScreen: point), from: nil)
                    let pixel = board.convertToBacking(view)
                    maxError = max(maxError, abs(pixel.x - CGFloat(x) - 0.5), abs(pixel.y - CGFloat(h-y) + 0.5))
                }
                print("scale", host.backingScaleFactor, "pixels", w, h, "max pixel error", maxError)
                guard maxError <= 0.5 else { throw Failure.conversion }
            }
        }
        board.setFrameSize(CGSize(width: 320, height: 160))
        try await settle()
        let origin = host.frame.origin
        var old = board.geometryID
        host.setFrameOrigin(CGPoint(x: origin.x + 12, y: origin.y))
        try await settle()
        host.setFrameOrigin(origin)
        try await settle()
        guard old != board.geometryID else { throw Failure.move }
        print("PASS move and restore")
        old = board.geometryID
        host.setContentSize(CGSize(width: 420, height: 260))
        try await settle()
        host.setContentSize(CGSize(width: 400, height: 240))
        try await settle()
        guard old != board.geometryID else { throw Failure.resize }
        print("PASS resize and restore")
        old = board.geometryID
        guard host.makeFirstResponder(nil), host.makeFirstResponder(board),
              old != board.geometryID else { throw Failure.responder }
        let rect = host.convertToScreen(board.convert(board.bounds, to: nil))
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard board.owns(center) else { throw Failure.uncovered }
        cover.setFrameOrigin(CGPoint(x: center.x - 40, y: center.y - 40))
        cover.orderFront(nil)
        try await settle()
        guard !board.owns(center) else { throw Failure.cover }
        print("PASS responder and covered center")
        old = board.geometryID
        guard NSApp.isActive, host.isKeyWindow else { throw Failure.focus }
        cover.makeKeyAndOrderFront(nil)
        try await settle()
        guard cover.isKeyWindow, !host.isKeyWindow, board.geometryID != old else { throw Failure.focus }
        cover.orderOut(nil)
        host.makeKeyAndOrderFront(nil)
        try await settle()
        guard host.isKeyWindow, board.owns(center), board.geometryID != old,
              board.state.marks == 0, board.state.held == nil else { throw Failure.interruption }
        print("PASS key loss and recovery, no marks or held keys")
    }
}
