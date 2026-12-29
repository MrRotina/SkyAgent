import AppKit

private final class Mark: NSButton {
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func keyDown(with event: NSEvent) {}
    var accept: (() -> Bool)?
    override func accessibilityPerformPress() -> Bool { accept?() ?? false }
}

@main @MainActor final class Fixture: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let tag = UUID().uuidString
    private let button = Mark(title: "Mark 0", target: nil, action: nil)
    private let confirm = NSButton(title: "确认一次", target: nil, action: nil)
    private let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 160),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private var expires: TimeInterval = 0
    private var confirmed = false
    private var dry = true
    private var stopOnly = false
    private var monitor: Any?
    private var parent: NSRunningApplication?
    static func main() {
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.regular)
        let fixture = Fixture()
        app.delegate = fixture
        withExtendedLifetime(fixture) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Bundle.main.bundleIdentifier == "com.skyagent.pressfixture",
              let host = NSRunningApplication(processIdentifier: getppid()),
              host.bundleIdentifier == "com.skyagent.presscontroller",
              let url = host.bundleURL,
              url.appendingPathComponent("Contents/PlugIns/PressFixture.app").standardizedFileURL.path == Bundle.main.bundleURL.standardizedFileURL.path,
              CommandLine.arguments.count == 2, ["--dry", "--single", "--stop"].contains(CommandLine.arguments[1]),
              isatty(STDOUT_FILENO) == 0 else { NSApp.terminate(nil); return }
        parent = host
        stopOnly = CommandLine.arguments[1] == "--stop"
        dry = CommandLine.arguments[1] != "--single"
        w.title = "SkyAgent · 空白测试目标"
        w.setAccessibilityIdentifier(tag)
        w.isReleasedWhenClosed = false
        w.delegate = self
        button.setAccessibilityIdentifier("mark-" + tag)
        button.frame = NSRect(x: 100, y: 60, width: 120, height: 40)
        button.accept = { [weak self] in self?.mark() ?? false }
        confirm.frame = NSRect(x: 50, y: 10, width: 220, height: 36)
        confirm.isEnabled = false
        confirm.target = self
        confirm.action = #selector(approve)
        confirm.title = dry ? "确认离线演练（不发送）" : "确认一次 AXPress"
        let hint = NSTextField(labelWithString: dry ? "离线演练 · 45 秒内确认 · Esc 取消" : "15 秒内确认 · Esc 取消 · ⌃⌥⌘K 急停")
        hint.frame = NSRect(x: 24, y: 112, width: 285, height: 28)
        if stopOnly {
            confirm.isHidden = true
            hint.stringValue = "仅急停 ⌃⌥⌘K · 不发送 · Esc 取消"
        }
        if !dry || stopOnly {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 40, event.modifierFlags.intersection([.command, .control, .option, .shift]) == [.control, .option, .command] else { return event }
                self?.expires = 0
                self?.confirm.isEnabled = false
                print("local-stop")
                fflush(stdout)
                return nil
            }
        }
        let cancel = NSButton(title: "取消", target: self, action: #selector(stop))
        cancel.keyEquivalent = "\u{1b}"
        cancel.frame = NSRect(x: 230, y: 60, width: 80, height: 40)
        for view in [button, confirm, hint, cancel] { w.contentView?.addSubview(view) }
        w.center()
        w.makeKeyAndOrderFront(nil)
        let duration: TimeInterval = dry ? 45 : 15
        expires = ProcessInfo.processInfo.systemUptime + duration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self = self, self.w.isVisible, self.expires > 0, !self.confirmed else { return }
            _ = NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps])
            self.w.makeKeyAndOrderFront(nil)
            self.w.makeFirstResponder(self.button)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self = self else { return }
                self.confirm.isEnabled = !self.stopOnly && self.ready()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in self?.stop() }
    }

    private func ready() -> Bool {
        let point = NSPoint(x: 160, y: 80)
        return parent?.isTerminated == false && parent?.processIdentifier == getppid() && ProcessInfo.processInfo.systemUptime < expires && NSApp.isActive && w.isKeyWindow &&
              w.firstResponder === button && w.attachedSheet == nil && button.title == "Mark 0" &&
              w.contentView?.hitTest(point) === button &&
              NSWindow.windowNumber(at: w.convertPoint(toScreen: point), belowWindowWithWindowNumber: 0) == w.windowNumber
    }

    @objc private func approve() {
        guard !stopOnly, !confirmed, w.makeFirstResponder(button), ready() else {
            print(!NSApp.isActive || !w.isKeyWindow ? "focus" : w.firstResponder !== button ? "responder" : "surface")
            fflush(stdout)
            expires = 0
            confirm.isEnabled = false
            return
        }
        confirmed = true
        confirm.isEnabled = false
        expires = min(expires, ProcessInfo.processInfo.systemUptime + 5)
        let center = w.convertPoint(toScreen: NSPoint(x: 160, y: 80))
        print(tag, w.windowNumber, center.x, center.y)
        fflush(stdout)
    }
    private func mark() -> Bool {
        guard confirmed, !dry, ready() else { return false }
        button.title = "Mark 1"
        return true
    }
    @objc private func stop() { expires = 0; w.close() }
    func windowDidResignKey(_ notification: Notification) { expires = 0; confirm.isEnabled = false }
    func applicationWillTerminate(_ notification: Notification) { if let m = monitor { NSEvent.removeMonitor(m) } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
