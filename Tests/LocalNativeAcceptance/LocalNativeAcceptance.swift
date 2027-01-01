import AppKit
import ApplicationServices

/// This source is never linked into the ordinary app. Building it cannot
/// enable native delivery in Home or the older ClickTargetController.
#if LOCAL_NATIVE_ACCEPTANCE
@MainActor private final class AcceptanceBoard: NSView {
    let instance = UUID()
    var record: LocalInputReceipt?
    var bound: LocalInputSnapshot?
    var verifyCurrent: (() -> Bool)?
    var onReceipt: ((LocalInputReceipt) -> Void)?
    private var marked = false

    override var acceptsFirstResponder: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill(); bounds.fill()
        (marked ? NSColor.systemBlue : NSColor.systemRed).setFill()
        NSBezierPath(ovalIn: CGRect(x: bounds.midX - 15, y: bounds.midY - 15, width: 30, height: 30)).fill()
        let caption = marked ? "已收到匹配的按下与释放" : "自有无害测试区域 · 等待接收"
        (caption as NSString).draw(at: CGPoint(x: 12, y: 12), withAttributes: [.foregroundColor: NSColor.labelColor])
    }

    private func observe(_ e: NSEvent, _ operation: LocalInputOperation, _ pressed: Bool) {
        guard var current = record, let token = e.cgEvent?.getIntegerValueField(.eventSourceUserData),
              token == current.token else { return }
        let kindMatches: Bool
        switch operation {
        case .centerClick:
            let p = convert(e.locationInWindow, from: nil)
            kindMatches = abs(p.x - bounds.midX) <= 2 && abs(p.y - bounds.midY) <= 2
        case .spaceTap:
            kindMatches = e.keyCode == 49 && !e.isARepeat
        }
        current.observe(token: token, operation: operation, pressed: pressed,
                        eligible: kindMatches && verifyCurrent?() == true)
        record = current
        if !current.valid || current.up == 1 {
            marked = current.valid && current.down == 1 && current.up == 1
            needsDisplay = true
            onReceipt?(current)
        }
    }
    override func mouseDown(with event: NSEvent) { observe(event, .centerClick, true) }
    override func mouseUp(with event: NSEvent) { observe(event, .centerClick, false) }
    override func keyDown(with event: NSEvent) { observe(event, .spaceTap, true) }
    override func keyUp(with event: NSEvent) { observe(event, .spaceTap, false) }
}

/// A normal local application, not a privileged service or an independent
/// controller. Its only permitted sink is its *own* dedicated test view.
@MainActor private final class AcceptanceController: NSObject, NSWindowDelegate, NSApplicationDelegate {
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 345),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    let board = AcceptanceBoard(frame: CGRect(x: 120, y: 115, width: 320, height: 160))
    private let gate = LocalInputGate(owner: getpid())
    private let status = NSTextField(wrappingLabelWithString: "未提交。先检查本应用正式授权，再准备一次测试。")
    private let confirmButton = NSButton(title: "确认一次实际事件", target: nil, action: nil)
    private var approval: LocalInputGate.Review?
    private var currentTarget: LocalInputSnapshot?
    private var submittedAt: TimeInterval?

    func applicationDidFinishLaunching(_ notification: Notification) {
        show()
        DispatchQueue.main.async { [weak self] in self?.requestFocus() }
    }

    @objc private func requestFocus() {
        guard gate.state == .idle else { return }
        let accepted = NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps, .activateAllWindows])
        window.makeKeyAndOrderFront(nil)
        if NSApp.isActive && window.isKeyWindow { window.makeFirstResponder(board) }
        status.stringValue = accepted ? "已请求激活专用画板。准备前仍须权限、前台与焦点全部通过。" : "系统未接受激活请求，未发事件。"
    }

    func show() {
        window.title = "SkyAgent 本机原生事件专用验收（非正式应用）"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let container = NSView(frame: CGRect(x: 0, y: 0, width: 560, height: 345))
        let heading = NSTextField(labelWithString: "仅向本窗口自身发送一次鼠标或空格事件。不会自动执行普通任务。")
        heading.frame = CGRect(x: 18, y: 308, width: 524, height: 22)
        container.addSubview(heading); container.addSubview(board)
        let permission = NSButton(title: "只读检查权限", target: self, action: #selector(preflight))
        let mouse = NSButton(title: "准备中心单击", target: self, action: #selector(prepareMouse))
        let key = NSButton(title: "准备空格", target: self, action: #selector(prepareKey))
        let focus = NSButton(title: "激活画板", target: self, action: #selector(requestFocus))
        let stop = NSButton(title: "停止", target: self, action: #selector(cancel))
        for (button, x, width) in [(permission, 15, 115), (mouse, 136, 115), (key, 257, 90), (focus, 353, 90), (stop, 450, 85)] {
            button.frame = CGRect(x: x, y: 80, width: width, height: 26); container.addSubview(button)
        }
        confirmButton.target = self; confirmButton.action = #selector(confirm)
        confirmButton.frame = CGRect(x: 365, y: 48, width: 170, height: 28)
        confirmButton.isEnabled = false
        container.addSubview(confirmButton)
        status.frame = CGRect(x: 18, y: 8, width: 340, height: 66); container.addSubview(status)
        window.contentView = container
        board.verifyCurrent = { [weak self] in
            guard let self, let bound = self.currentTarget, let now = self.snapshot(), let tick = self.submittedAt
            else { return false }
            return now.sameTarget(bound) && now.eligible(owner: getpid(), now: self.now) && (0...1).contains(self.now - tick)
        }
        board.onReceipt = { [weak self] receipt in self?.receive(receipt) }
        // Invalidate before submission on geometry/focus changes. A submitted
        // pair is never recalled or replayed, even if a view changes.
        let nc = NotificationCenter.default
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didChangeScreenNotification, NSWindow.willMiniaturizeNotification] {
            nc.addObserver(self, selector: #selector(invalidateNotification(_:)), name: name, object: window)
        }
        nc.addObserver(self, selector: #selector(invalidateNotification(_:)),
                       name: NSApplication.didResignActiveNotification, object: NSApp)
        window.center()
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(board)
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    @objc private func preflight() {
        guard gate.state == .idle else { return }
        let ax = AXIsProcessTrusted(), post = CGPreflightPostEventAccess()
        status.stringValue = "本应用当前 AX：\(ax ? "已允许" : "未允许")，事件发送：\(post ? "已允许" : "未允许")。未发事件。"
    }

    private func snapshot() -> LocalInputSnapshot? {
        let pid = getpid()
        guard Bundle.main.bundleIdentifier == "com.skyagent.localnativeacceptance",
              board.window === window, board.superview === window.contentView,
              window.isVisible, !window.isMiniaturized, window.attachedSheet == nil,
              window.occlusionState.contains(.visible), board.visibleRect == board.bounds,
              NSScreen.screens.count == 1, let screen = window.screen,
              screen.frame.origin == .zero, let primary = NSScreen.screens.first,
              primary.frame == screen.frame, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return nil }
        let rect = window.convertToScreen(board.convert(board.bounds, to: nil))
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard screen.frame.contains(rect), let content = window.contentView else { return nil }
        let point = content.convert(window.convertPoint(fromScreen: center), from: nil)
        let owns = NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: 0) == window.windowNumber &&
            content.hitTest(point) === board
        return LocalInputSnapshot(instance: board.instance, pid: pid, window: window.windowNumber,
            geometry: rect, point: center, tick: now,
            focused: NSApp.isActive && window.isKeyWindow && window.firstResponder === board,
            ownsPoint: owns, accessible: AXIsProcessTrusted(), postAllowed: CGPreflightPostEventAccess())
    }

    @objc private func prepareMouse() { prepare(.centerClick) }
    @objc private func prepareKey() { prepare(.spaceTap) }
    private func prepare(_ op: LocalInputOperation) {
        guard gate.state == .idle else { return }
        guard NSApp.isActive, window.isKeyWindow else {
            status.stringValue = "专用画板未激活，请点激活画板。未准备、未发事件。"
            return
        }
        window.makeFirstResponder(board)
        guard let sample = snapshot(), let next = gate.prepare(op, snapshot: sample, now: now) else {
            status.stringValue = "未准备：权限、窗口焦点、遮挡或几何不满足。没有发事件。"
            return
        }
        approval = next
        confirmButton.isEnabled = true
        status.stringValue = op == .centerClick ? "准备一次中心点击。8 秒内确认，目标变化即停止。" : "准备一次空格按下并释放。8 秒内确认。"
    }

    @objc private func confirm() {
        confirmButton.isEnabled = false
        guard NSApp.isActive, window.isKeyWindow, let candidate = approval else { cancel(); return }
        window.makeFirstResponder(board)
        approval = nil
        guard let sample = snapshot(), let ticket = gate.consume(candidate, current: sample, now: now),
              let screen = window.screen, let source = CGEventSource(stateID: .privateState) else {
            cancel(); return
        }
        let down, up: CGEvent?
        switch ticket.operation {
        case .centerClick:
            let quartz = CGPoint(x: sample.point.x, y: screen.frame.height - sample.point.y)
            down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: quartz, mouseButton: .left)
            up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: quartz, mouseButton: .left)
        case .spaceTap:
            down = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: true)
            up = CGEvent(keyboardEventSource: source, virtualKey: 49, keyDown: false)
        }
        guard let down, let up else { cancel(); return }
        for event in [down, up] {
            event.setIntegerValueField(.eventSourceUserData, value: ticket.token)
            event.flags = []
        }
        if ticket.operation == .centerClick {
            down.setIntegerValueField(.mouseEventClickState, value: 1)
            up.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        // Last possible snapshot before any system input. No app discovery,
        // other PID selection, event tap or global fallback.
        guard let last = snapshot(), last.sameTarget(sample), last.eligible(owner: getpid(), now: now),
              gate.state == .reserved, (0...0.5).contains(now - sample.tick), gate.markSubmitted(ticket) else { cancel(); return }
        currentTarget = last
        board.record = LocalInputReceipt(token: ticket.token, operation: ticket.operation)
        submittedAt = now
        status.stringValue = "已尝试提交；等待实际窗口回执，不会自动重试。"
        // Both events are created before submitting. The matching up always
        // targets the same PID immediately; never move release to another app.
        down.postToPid(getpid())
        up.postToPid(getpid())
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.gate.state == .attempted else { return }
            self.stop("等待回执超时")
        }
    }

    private func receive(_ receipt: LocalInputReceipt) {
        guard gate.state == .attempted else { return }
        if gate.confirm(receipt) {
            status.stringValue = "本机自有窗口已收到一次按下与释放；仍不代表跨应用控制验收。"
        } else {
            status.stringValue = "回执异常：结果未知，禁止重试。按下 \(receipt.down)，释放 \(receipt.up)。"
        }
        board.record = nil; currentTarget = nil
    }

    @objc private func invalidateNotification(_ note: Notification) {
        if gate.state == .review || gate.state == .reserved || gate.state == .attempted {
            let reason = note.name == NSApplication.didResignActiveNotification ? "应用失去前台" :
                note.name == NSWindow.didResignKeyNotification ? "窗口失去焦点" : "窗口几何或可见状态改变"
            stop(reason)
        }
    }
    @objc private func cancel() { stop("操作员停止") }
    private func stop(_ reason: String) {
        let down = board.record?.down ?? 0, up = board.record?.up ?? 0
        gate.stop(); approval = nil; confirmButton.isEnabled = false
        board.record = nil; currentTarget = nil
        status.stringValue = gate.state == .unknown ? "提交结果未知，已停止；没有自动重放。\(reason) · 匹配按下 \(down)，释放 \(up)。" : "已停止，未提交新事件。\(reason)。"
    }
    func windowWillClose(_ notification: Notification) {
        cancel()
        NotificationCenter.default.removeObserver(self)
        NSApp.terminate(nil)
    }
}

@main @MainActor private enum LocalNativeAcceptance {
    static func main() {
        guard Bundle.main.bundleIdentifier == "com.skyagent.localnativeacceptance",
              CommandLine.arguments.count == 1 else { exit(2) }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let controller = AcceptanceController()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}
#endif
