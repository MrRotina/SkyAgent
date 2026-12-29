import AppKit

/// A blank single-button receiver. No external content, keystrokes or event posting.
@main @MainActor final class Fixture: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let tag = UUID().uuidString
    private let button = NSButton(title: "Mark 0", target: nil, action: nil)
    private let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 160),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private var expires: TimeInterval = 0
    static func main() {
        let app = NSApplication.shared
        let fixture = Fixture()
        app.delegate = fixture
        withExtendedLifetime(fixture) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Bundle.main.bundleIdentifier == "com.skyagent.pressfixture" else { NSApp.terminate(nil); return }
        w.title = "SkyAgent · Synthetic"
        w.setAccessibilityIdentifier(tag)
        w.isReleasedWhenClosed = false
        w.delegate = self
        button.setAccessibilityIdentifier("mark-" + tag)
        button.frame = NSRect(x: 100, y: 60, width: 120, height: 40)
        button.target = self
        button.action = #selector(mark)
        w.contentView?.addSubview(button)
        w.center()
        w.makeKeyAndOrderFront(nil)
        let center = w.convertPoint(toScreen: NSPoint(x: 160, y: 80))
        expires = ProcessInfo.processInfo.systemUptime + 15
        guard w.makeFirstResponder(button), w.firstResponder === button else { w.close(); return }
        // Only the launching controller's private pipe should receive this handshake.
        print(tag, w.windowNumber, center.x, center.y)
        fflush(stdout)
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.w.close() }
    }

    @objc private func mark() {
        let point = NSPoint(x: 160, y: 80)
        guard ProcessInfo.processInfo.systemUptime < expires, NSApp.isActive, w.isKeyWindow,
              w.firstResponder === button, w.attachedSheet == nil, button.title == "Mark 0",
              w.contentView?.hitTest(point) === button,
              NSWindow.windowNumber(at: w.convertPoint(toScreen: point), belowWindowWithWindowNumber: 0) == w.windowNumber
        else { return }
        button.title = "Mark 1"
    }
    func windowDidResignKey(_ notification: Notification) { expires = 0 }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
