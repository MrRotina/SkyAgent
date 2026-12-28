import AppKit
import ApplicationServices

@main @MainActor final class Probe: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 350),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let board = NativeBoard(frame: NSRect(x: 100, y: 145, width: 320, height: 160))
    private let status = NSTextField(labelWithString: "idle")
    private var session: ProbeSession?
    private var confirmButton: NSButton!
    private var monitor: Timer?

    static func main() {
        let app = NSApplication.shared
        let delegate = Probe()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.delegate = self
        window.title = "SkyAgent · 专用原生画板 · 不发送系统事件"
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(board)
        status.frame = NSRect(x: 18, y: 88, width: 490, height: 46)
        status.maximumNumberOfLines = 2
        window.contentView?.addSubview(status)
        for (index, title) in ["准备中心标记", "准备按住空格", "确认执行一次", "急停 Esc"].enumerated() {
            let button = NSButton(title: title, target: self, action: #selector(operate(_:)))
            button.tag = index
            button.frame = NSRect(x: 10 + index * 125, y: 32, width: 123, height: 35)
            if index == 2 { confirmButton = button; button.isEnabled = false }
            if index == 3 { button.keyEquivalent = "\u{1b}" }
            window.contentView?.addSubview(button)
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
        monitor = Timer.scheduledTimer(timeInterval: 0.1, target: self, selector: #selector(tick(_:)),
                                       userInfo: nil, repeats: true)
        refresh()
    }

    @objc private func tick(_ timer: Timer) { refresh() }

    @objc private func operate(_ button: NSButton) {
        guard button.tag != 3 else { halt(); return }
        guard AXIsProcessTrusted(), window.isKeyWindow else { halt(); return }
        if button.tag == 2 {
            guard let current = session, let id = current.ticket, window.firstResponder === board
            else { halt(); return }
            current.confirm(id)
        } else {
            guard session?.lab.running != true, session?.ticket == nil,
                  window.makeFirstResponder(board), let surface = try? board.snapshot()
            else { halt(); return }
            if session == nil {
                session = ProbeSession(identity: surface.identity, port: board)
            }
            do { try session?.arm(hold: button.tag == 1) }
            catch { halt() }
        }
        refresh()
    }

    private func refresh() {
        let trusted = AXIsProcessTrusted()
        if let current = session, current.ticket != nil || current.lab.running {
            if !trusted || !window.isKeyWindow || window.firstResponder !== board ||
                (current.lab.plan.map { ProcessInfo.processInfo.systemUptime - $0.observation.time > 10 } ?? false) {
                current.stop()
            }
        }
        confirmButton.isEnabled = trusted && session?.ticket != nil
        guard trusted else { status.stringValue = "锁定 · 未获得辅助功能权限，不会自动申请"; return }
        guard let current = session else { status.stringValue = "idle · 仅此画板，先准备再确认"; return }
        let outcome = current.lab.audit.last.map { $0.failure?.rawValue ?? "验证通过" } ?? "待命"
        let phase = current.lab.stopped ? "已急停，重新启动试验后才能继续" : current.gate.state.rawValue
        status.stringValue = phase + " · " + (current.lab.plan?.action.label ?? outcome) +
            (board.state.held == nil ? " · 按键已释放" : " · 按住中")
        board.needsDisplay = true
    }

    private func halt() { session?.stop(); refresh() }
    func windowDidResignKey(_ notification: Notification) { halt() }
    func windowWillClose(_ notification: Notification) { monitor?.invalidate(); session?.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { session?.stop() }
}
