import SwiftUI
import AppKit
import ApplicationServices

@MainActor public struct DesktopActionButton: View {
    @StateObject private var host = DesktopHost()
    public init() {}
    public var body: some View {
        Button("动作试验") { host.open() }
            .onDisappear { host.close() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in host.close() }
    }
}

@MainActor private final class DesktopHost: NSObject, ObservableObject, NSWindowDelegate {
    private static let allowance = DesktopAllowance()
    private var window: NSWindow?
    private var board: NativeBoard?
    private var trial: DesktopTrial?
    private var timer: Timer?
    private let status = NSTextField(labelWithString: "")
    private let native = NSButton(checkboxWithTitle: "原生窗口内点击一次（需要辅助功能）", target: nil, action: nil)
    private let prepare = NSButton(title: "准备中心点击", target: nil, action: nil)
    private let confirm = NSButton(title: "确认执行一次", target: nil, action: nil)
    private let stop = NSButton(title: "急停 Esc", target: nil, action: nil)

    func open() {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 350),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window = w
        w.delegate = self
        w.isReleasedWhenClosed = false
        w.title = "SkyAgent · 仅本窗口合成画板 · 30 秒"
        trial = DesktopTrial(allowance: Self.allowance)
        native.state = .off
        native.frame = NSRect(x: 20, y: 305, width: 500, height: 30)
        status.frame = NSRect(x: 20, y: 62, width: 500, height: 52)
        status.maximumNumberOfLines = 2
        w.contentView?.addSubview(native)
        w.contentView?.addSubview(status)
        for (i,b) in [prepare, confirm, stop].enumerated() {
            b.frame = NSRect(x: 18 + 170*i, y: 15, width: 160, height: 38)
            b.target = self
            b.action = #selector(handle(_:))
            w.contentView?.addSubview(b)
        }
        stop.keyEquivalent = "\u{1b}"
        native.target = self
        native.action = #selector(configure)
        w.center()
        w.makeKeyAndOrderFront(nil)
        configure()
        if !NSApp.isActive {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak w] in
                guard let self = self, let w = w, self.window === w, w.isVisible,
                      self.trial?.session == nil, self.trial?.ended == false else { return }
                _ = NSRunningApplication.current.activate(options: [.activateIgnoringOtherApps])
                w.makeKeyAndOrderFront(nil)
                w.makeFirstResponder(self.board)
            }
        }
        timer = Timer.scheduledTimer(timeInterval: 0.05, target: self, selector: #selector(refresh),
                                     userInfo: nil, repeats: true)
    }

    @objc private func configure() {
        guard let t = trial, t.session == nil, !t.ended else { return }
        board?.removeFromSuperview()
        let b = NativeBoard(desktopFrame: NSRect(x: 110, y: 130, width: 320, height: 160),
                            native: native.state == .on)
        board = b
        window?.contentView?.addSubview(b)
        window?.makeFirstResponder(b)
        refresh()
    }

    @objc private func handle(_ sender: NSButton) {
        guard let t = trial, let b = board, let w = window else { return }
        guard sender !== stop, NSApp.isActive, w.isKeyWindow, w.firstResponder === b else {
            t.stop(); refresh(); return
        }
        do {
            if sender === prepare { try t.prepare(b, native: b.mode == .native) }
            else if sender === confirm { t.confirm() }
        } catch {
            t.stop()
            refresh()
            status.stringValue = "已拒绝 · " + ((error as? Block)?.rawValue ?? "execution")
            return
        }
        refresh()
    }

    @objc private func refresh() {
        guard let t = trial, let w = window, let b = board else { return }
        let focus = NSApp.isActive && w.isKeyWindow && w.firstResponder === b
        t.poll(focused: focus || t.session == nil)
        let trusted = AXIsProcessTrusted()
        let real = b.mode == .native
        if real && !trusted { t.stop() }
        native.isEnabled = trusted && Self.allowance.available && !t.ended && t.session == nil
        prepare.isEnabled = !t.ended && t.canPrepare && focus && t.session == nil && (!real || native.isEnabled)
        confirm.isEnabled = !t.ended && focus && t.session?.ticket != nil && (!real || trusted)
        let outcome = t.session?.lab.audit.last.map { $0.failure?.rawValue ?? "验证通过" }
        let phase = t.ended ? "已急停或到期" : !focus ? "等待聚焦" : outcome ?? t.session?.gate.state.rawValue ?? "idle"
        status.stringValue = (real ? "原生" : "模拟") + " · 中心 (160, 80) · " + phase +
            "\n准备后 10 秒内确认 · 原生名额 " + (Self.allowance.available ? "1" : "0") +
            (trusted ? " · 已授权" : " · 未获辅助功能权限")
        if t.ended { timer?.invalidate() }
    }
    func windowDidResignKey(_ notification: Notification) { trial?.stop(); refresh() }
    func windowWillClose(_ notification: Notification) {
        trial?.stop()
        timer?.invalidate()
        window = nil
        board = nil
        trial = nil
    }
    func close() { window?.close() }
}
