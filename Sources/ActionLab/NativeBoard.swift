import AppKit
import ApplicationServices
import SwiftUI

/// A private board instance is the only sink. No global event posting or
/// retargeting. The desktop fixture accepts one fixed action.
@MainActor final class NativeBoard: NSView, BoardPort {
    enum Mode { case probe, dry, native }
    private(set) var mode: Mode = .probe
    private(set) var geometryID = UUID()
    private final class Watch {
        let name: Notification.Name
        weak var object: AnyObject?
        init(_ name: Notification.Name, _ object: AnyObject) { self.name = name; self.object = object }
    }
    private var watched: [Watch] = []

    @objc private func geometryChanged(_ note: Notification) {
        geometryID = UUID()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for watch in watched {
            NotificationCenter.default.removeObserver(self, name: watch.name, object: watch.object)
        }
        watched.removeAll()
        geometryID = UUID()
        guard let host = window else { return }
        postsFrameChangedNotifications = true
        postsBoundsChangedNotifications = true
        let center = NotificationCenter.default
        func watch(_ name: Notification.Name, _ object: AnyObject) {
            watched.append(Watch(name, object))
            center.addObserver(self, selector: #selector(geometryChanged(_:)), name: name, object: object)
        }
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                     NSWindow.didChangeScreenNotification, NSWindow.didChangeBackingPropertiesNotification,
                     NSWindow.didResignKeyNotification, NSWindow.willMiniaturizeNotification,
                     NSWindow.willCloseNotification, NSWindow.didChangeOcclusionStateNotification] {
            watch(name, host)
        }
        watch(NSView.frameDidChangeNotification, self)
        watch(NSView.boundsDidChangeNotification, self)
        watch(NSApplication.didResignActiveNotification, NSApp)
        watch(NSApplication.didChangeScreenParametersNotification, NSApp)
    }

    override func resignFirstResponder() -> Bool {
        geometryID = UUID()
        return super.resignFirstResponder()
    }

    private var expectedEvent: NSEvent?
    var requiresAllowance: Bool { mode == .native }
    private var pressed = false
    private var completed = false
    private var consumed = false

    private weak var owner: NSWindow?
    convenience init(desktopFrame: NSRect, native: Bool, owner: NSWindow) {
        self.init(frame: desktopFrame)
        self.owner = owner
        mode = native ? .native : .dry
    }

    override func mouseDown(with event: NSEvent) {
        guard mode == .native, event === expectedEvent, !pressed else { return }
        pressed = true
    }

    override func mouseUp(with event: NSEvent) {
        guard mode == .native, event === expectedEvent, pressed else { return }
        pressed = false
        completed = true
    }

    private func click(_ point: CGPoint, _ expected: Surface) throws {
        guard !consumed, let w = window else { throw Block.forbidden }
        consumed = true
        defer { expectedEvent = nil; pressed = false }
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            try validate(.point(x: 160, y: 80), point, expected)
            guard let event = NSEvent.mouseEvent(with: type, location: w.convertPoint(fromScreen: point),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
            else { throw Block.execution }
            expectedEvent = event
            w.sendEvent(event)
            expectedEvent = nil
            guard type == .leftMouseDown ? pressed : completed else { throw Block.verification }
        }
        try validate(.point(x: 160, y: 80), point, expected)
    }

    let instance = UUID()
    private(set) var state = Board()
    override func draw(_ dirtyRect: NSRect) {
        NSColor.controlBackgroundColor.setFill()
        bounds.fill()
        if state.marks > 0 {
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: NSRect(x: state.x - 6, y: 160 - state.y - 6, width: 12, height: 12)).fill()
        }
        let label = "标记 \(state.marks) · 空格完成 \(state.taps)"
        (label as NSString).draw(at: NSPoint(x: 12, y: 12), withAttributes: [.foregroundColor: NSColor.labelColor])
    }
    override var acceptsFirstResponder: Bool { true }

    func snapshot() throws -> Surface {
        if mode == .probe {
            guard AXIsProcessTrusted() else { throw Block.permission }
        } else {
            guard let pinned = owner, window === pinned, superview === pinned.contentView,
                  Bundle.main.bundleIdentifier == "com.skyagent.local" else { throw Block.target }
        }
        guard let w = window, let bundle = Bundle.main.bundleIdentifier,
              w.isVisible, !w.isMiniaturized, w.attachedSheet == nil,
              !isHiddenOrHasHiddenAncestor, visibleRect == bounds,
              w.occlusionState.contains(.visible) else { throw Block.target }
        let id = BindingID(scope: mode == .probe ? .probe : .desktop, bundle: bundle, pid: ProcessInfo.processInfo.processIdentifier,
                           window: w.windowNumber, instance: instance)
        let rect = w.convertToScreen(convert(bounds, to: nil))
        return Surface(identity: id, frame: rect, focused: NSApp.isActive && w.isKeyWindow &&
                       w.firstResponder === self, trusted: true, geometryID: geometryID)
    }

    func owns(_ point: CGPoint) -> Bool {
        guard let w = window, let content = w.contentView,
              NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) == w.windowNumber
        else { return false }
        let local = content.convert(w.convertPoint(fromScreen: point), from: nil)
        return content.hitTest(local) === self
    }

    private func validate(_ action: Action, _ point: CGPoint?, _ expected: Surface) throws {
        guard try snapshot() == expected, try expected.point(action, pinned: expected.identity) == point
        else { throw Block.target }
        if let p = point, !owns(p) { throw Block.obscured }
    }

    func begin(_ action: Action, at point: CGPoint?, expected: Surface) throws {
        try validate(action, point, expected)
        if case let .hold(key, _) = action { state.held = key }
    }

    func commit(_ action: Action, at point: CGPoint?, expected: Surface) throws {
        try validate(action, point, expected)
        switch action {
        case let .point(x, y):
            if mode == .native {
                guard let p = point else { throw Block.bounds }
                try click(p, expected)
            }
            state.x = x
            state.y = y
            state.marks += 1
        case let .hold(key, _):
            guard state.held == key else { throw Block.execution }
            state.taps += 1
        case .scroll, .typeText, .chord, .clearBoard: throw Block.forbidden
        }
        state.revision += 1
        needsDisplay = true
    }

    func release(_ key: Action.Key) {
        if state.held == key { state.held = nil }
    }
}

struct GuardStatus: View {
    @ObservedObject var executor: GuardedExecutor
    var body: some View { Text("受控执行器 · " + executor.state.rawValue) }
}
