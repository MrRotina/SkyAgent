import AppKit
import ApplicationServices

@main @MainActor final class Probe: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 350),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let board = NativeBoard(frame: NSRect(x: 100, y: 145, width: 320, height: 160))
    private let status = NSTextField(labelWithString: "idle")
    private var session: ProbeSession?
    private var confirmButton: NSButton!
    private var activation = 0
    private var reason = ""
    private var monitor: Timer?

    static func main() {
        let app = NSApplication.shared
        // Launch Services may already have assigned the regular policy.
        // A declined transition must not silently exit before presenting status.
        if app.activationPolicy() != .regular { _ = app.setActivationPolicy(.regular) }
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
        let activate = NSButton(title: "激活试验窗口", target: self, action: #selector(requestFocus))
        activate.frame = NSRect(x: 180, y: 309, width: 160, height: 32)
        window.contentView?.addSubview(activate)
        // Let Launch Services finish its launch disposition first.
        DispatchQueue.main.async { [weak self] in self?.requestFocus() }
        monitor = Timer.scheduledTimer(timeInterval: 0.1, target: self, selector: #selector(tick(_:)),
                                       userInfo: nil, repeats: true)
        refresh()
    }

    @objc private func requestFocus() {
        guard window.isVisible, session?.ticket == nil, session?.lab.running != true else { return }
        activation += 1
        let request = activation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self, self.activation == request, self.window.isVisible,
                  self.session?.ticket == nil, self.session?.lab.running != true else { return }
            self.bringForward()
        }
    }

    private func bringForward() {
        let accepted = NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
        reason = accepted ? "已请求前台" : "系统未接受前台请求"
        window.makeKeyAndOrderFront(nil)
        if NSApp.isActive && window.isKeyWindow { _ = window.makeFirstResponder(board) }
        refresh()
    }

    @objc private func tick(_ timer: Timer) { refresh() }

    @objc private func operate(_ button: NSButton) {
        reason = ""
        guard button.tag != 3 else { halt("手动急停"); return }
        guard AXIsProcessTrusted(), NSApp.isActive, window.isKeyWindow else { halt("未授权或非前台"); return }
        if button.tag == 2 {
            guard let current = session, let id = current.ticket, window.firstResponder === board
            else { halt("计划或画板焦点无效"); return }
            current.confirm(id)
        } else {
            guard session?.lab.running != true, session?.ticket == nil,
                  window.makeFirstResponder(board), let surface = try? board.snapshot()
            else { halt("计划或画板焦点无效"); return }
            if session == nil {
                session = ProbeSession(identity: surface.identity, port: board)
            }
            do { try session?.arm(hold: button.tag == 1) }
            catch { halt((error as? Block)?.rawValue ?? "准备失败") }
        }
        refresh()
    }

    private func refresh() {
        let trusted = AXIsProcessTrusted()
        if let current = session, current.ticket != nil || current.lab.running {
            if !trusted || !NSApp.isActive || !window.isKeyWindow || window.firstResponder !== board ||
                (current.lab.plan.map { ProcessInfo.processInfo.systemUptime - $0.observation.time > 10 } ?? false) {
                reason = current.lab.plan.map { ProcessInfo.processInfo.systemUptime - $0.observation.time > 10 } == true ? "计划过期" : "失焦或权限失效"
                current.stop()
            }
        }
        let foreground = NSApp.isActive && window.isKeyWindow
        confirmButton.isEnabled = trusted && foreground && window.firstResponder === board && session?.ticket != nil
        let focus = foreground ? (window.firstResponder === board ? "画板聚焦" : "窗口前台") : (NSApp.isActive ? "窗口非主键" : "应用后台")
        let prefix = (trusted ? "已授权" : "未授权") + " · " + focus + " · " + reason + "\n"
        guard trusted else { status.stringValue = prefix + "锁定 · 未获得辅助功能权限，不会自动申请"; return }
        guard let current = session else { status.stringValue = prefix + "idle · 仅此画板，先准备再确认"; return }
        let outcome = current.lab.audit.last.map { $0.failure?.rawValue ?? "验证通过" } ?? "待命"
        let phase = current.lab.stopped ? "已急停，重新启动试验后才能继续" : current.gate.state.rawValue
        status.stringValue = prefix + phase + " · " + (current.lab.plan?.action.label ?? outcome) +
            (board.state.held == nil ? " · 按键已释放" : " · 按住中")
        board.needsDisplay = true
    }

    private func halt(_ cause: String) { reason = cause; session?.stop(); refresh() }
    func windowDidResignKey(_ notification: Notification) { halt("窗口失焦") }
    func windowWillClose(_ notification: Notification) { activation += 1; monitor?.invalidate(); session?.stop() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { session?.stop() }
}
