import AppKit
import ApplicationServices

/// The controller owns registration before the child can present confirmation.
@MainActor private final class StopBridge: StopKey {
    var action: (() -> Void)?
    func install(_ stop: @escaping () -> Void) throws { action = stop }
    func remove() { action = nil }
}

@main @MainActor final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 216),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let opt = NSButton(checkboxWithTitle: "仅允许向内置 PressFixture 的 Mark 0 发送一次 AXPress", target: nil, action: nil)
    private let start = NSButton(title: "准备单次试验", target: nil, action: nil)
    private let dry = NSButton(title: "离线演练", target: nil, action: nil)
    private let cancel = NSButton(title: "急停 Esc", target: nil, action: nil)
    private let status = NSTextField(labelWithString: "")
    private let hotKey = GlobalStop()
    private let bridge = StopBridge()
    private let pipe = Pipe()
    private var child: Process?
    private var trial: PressTrial?
    private var timer: Timer?
    private var limit: TimeInterval = 0
    private var buffer = Data()
    #if STOP_ONLY
    private let stopOnly = true
    #else
    private let stopOnly = false
    #endif
    private var live = false
    private var finished = false
    private var used = false
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    static func main() {
        let app = NSApplication.shared
        _ = app.setActivationPolicy(.regular)
        let delegate = Controller()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ note: Notification) {
        guard Bundle.main.bundleIdentifier == "com.skyagent.presscontroller" else { NSApp.terminate(nil); return }
        window.title = "SkyAgent · 独立按钮试验"
        window.isReleasedWhenClosed = false
        window.delegate = self
        status.frame = NSRect(x: 20, y: 108, width: 480, height: 90)
        status.maximumNumberOfLines = 4
        opt.frame = NSRect(x: 20, y: 77, width: 480, height: 28)
        opt.state = .off
        window.contentView?.addSubview(status)
        window.contentView?.addSubview(opt)
        opt.target = self
        opt.action = #selector(update)
        for (i,b) in [dry,start,cancel].enumerated() {
            b.frame = NSRect(x: 15 + 164*i, y: 20, width: 150, height: 38)
            b.target = self
            b.action = #selector(handle(_:))
            window.contentView?.addSubview(b)
        }
        cancel.keyEquivalent = "\u{1b}"
        window.center()
        window.makeKeyAndOrderFront(nil)
        update()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self, self.window.isVisible, !self.used else { return }
            _ = NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps])
            self.window.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func update() {
        guard !used else { return }
        if stopOnly {
            opt.isHidden = true
            dry.isHidden = true
            start.title = "仅试验急停"
            status.stringValue = "仅验证 ⌃⌥⌘K · 无确认按钮 · 不发送 AXPress"
            return
        }
        let trusted = AXIsProcessTrusted()
        opt.isEnabled = trusted
        start.isEnabled = trusted && opt.state == .on
        dry.isEnabled = opt.state == .off
        status.stringValue = (trusted ? "已授权" : "未获辅助功能权限 · 原生试验锁定") +
            "\n离线演练不注册快捷键、不发送事件。\n原生试验限一次，目标窗口再次确认。全局急停 ⌃⌥⌘K。"
    }

    @objc private func handle(_ sender: NSButton) {
        guard sender !== cancel, !used else { end("已停止"); return }
        if stopOnly && (!window.isKeyWindow || !NSApp.isActive) {
            start.isEnabled = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self, !self.finished, self.window.isVisible else { return }
                _ = NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps])
                self.window.makeKeyAndOrderFront(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self = self, !self.finished else { return }
                    guard self.window.isKeyWindow, NSApp.isActive else { self.end("失焦停止"); return }
                    self.handle(self.start)
                }
            }
            return
        }
        guard window.isKeyWindow, NSApp.isActive else { end("失焦停止"); return }
        live = !stopOnly && sender === start
        guard stopOnly ? sender === start : (live ? (opt.state == .on && AXIsProcessTrusted()) : (sender === dry && opt.state == .off))
        else { end("未授权"); return }
        used = true
        for b in [start,dry,opt] { b.isEnabled = false }
        guard let bundle = Bundle.main.builtInPlugInsURL?.appendingPathComponent("PressFixture.app"),
              Identity.matches(bundle) else { end("签名拒绝"); return }
        do {
            if live || stopOnly {
                try hotKey.install { [weak self] in
                    self?.bridge.action?()
                    self?.end("全局急停")
                }
            }
            let process = Process()
            process.executableURL = bundle.appendingPathComponent("Contents/MacOS/PressFixture")
            process.arguments = stopOnly ? ["--stop"] : live ? ["--single"] : ["--dry"]
            process.standardOutput = pipe
            process.standardInput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            let fd = pipe.fileHandleForReading.fileDescriptor
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw Refusal.denied }
            try process.run()
            child = process
            limit = now + (live ? 17 : 47)
            status.stringValue = stopOnly ? "等待全局急停 · 发送 0" : live ? "等待目标确认 · ⌃⌥⌘K 全局急停" : "等待目标确认 · 离线演练"
            timer = Timer.scheduledTimer(timeInterval: 0.05, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        } catch { end("启动或快捷键注册失败") }
    }

    @objc private func tick() {
        guard !finished else { return }
        if trial?.phase == .verified { end("验证通过 · Mark 1 · 名额 0"); return }
        guard let child = child, child.isRunning, now < limit, !live || AXIsProcessTrusted()
        else { end("已停止 · 目标退出、超时或权限失效"); return }
        if let trial = trial {
            if trial.phase != .dispatched { end("试验停止"); return }
            return
        }
        var bytes = [UInt8](repeating: 0, count: 161)
        let n = read(pipe.fileHandleForReading.fileDescriptor, &bytes, bytes.count)
        if n < 0 && (errno == EAGAIN || errno == EINTR) { return }
        guard n > 0, buffer.count + n <= 160 else { end("握手拒绝"); return }
        buffer.append(contentsOf: bytes.prefix(n))
        guard buffer.last == 10 else { return }
        if stopOnly {
            end(buffer == Data("local-stop\n".utf8) ? "目标本地急停 · 未收到全局回调 · 发送 0" : "已拒绝 · 发送 0")
            return
        }
        if let error = String(data: buffer.dropLast(), encoding: .utf8), ["focus","responder","surface"].contains(error) {
            end("目标拒绝 · " + error)
            return
        }
        let pid = child.processIdentifier
        guard let line = String(data: buffer.dropLast(), encoding: .utf8), let h = Handshake(line)
        else { end("握手格式拒绝"); return }
        guard let app = NSRunningApplication(processIdentifier: pid), let url = app.bundleURL,
              app.bundleIdentifier == "com.skyagent.pressfixture" else { end("进程包身份拒绝"); return }
        guard let launch = childStart(pid) else { end("父进程或启动时间拒绝"); return }
        guard Identity.matches(url, pid: pid) else { end("运行签名拒绝"); return }
        guard child.isRunning, app.isActive else { end("进程焦点拒绝"); return }
        guard NSWindow.windowNumber(at: h.center, belowWindowWithWindowNumber: 0) == h.number
        else { end("窗口遮挡或编号拒绝"); return }
        guard live else { end("离线通过 · 签名、进程、窗口与确认已验证 · 发送 0"); return }
        #if !STOP_ONLY
        do {
            let destination = Destination(pid: pid, launch: launch, window: h.window, bundle: "com.skyagent.pressfixture")
            let port = try FixturePort(child: app, window: h.window, number: h.number, center: h.center)
            let t = PressTrial(expected: destination, port: port, key: bridge)
            trial = t
            let ticket = try t.arm(approved: true)
            guard !finished, child.isRunning, now < limit else { t.stop(); return }
            try t.confirm(ticket)
        } catch { end("目标或权限拒绝") }
        #endif
    }

    private func end(_ message: String) {
        guard !finished else { return }
        finished = true
        used = true
        timer?.invalidate()
        trial?.stop()
        bridge.remove()
        hotKey.remove()
        if let child = child, child.isRunning { child.terminate() }
        for b in [start,dry,opt,cancel] { b.isEnabled = false }
        status.stringValue = trial?.phase == .uncertain ? "结果未知 · 不重试" : message
    }
    func windowWillClose(_ note: Notification) { end("已关闭") }
    func applicationWillTerminate(_ note: Notification) { end("已退出") }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
