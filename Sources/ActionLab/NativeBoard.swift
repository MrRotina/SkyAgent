import AppKit
import ApplicationServices
import SwiftUI

/// A private board instance is the only sink. No global event posting or
/// retargeting. This class is compiled but never instantiated by the demo.
@MainActor final class NativeBoard: NSView, BoardPort {
    let instance = UUID()
    private(set) var state = Board()
    override var acceptsFirstResponder: Bool { true }

    func snapshot() throws -> Surface {
        guard AXIsProcessTrusted() else { throw Block.permission }
        guard let w = window, let bundle = Bundle.main.bundleIdentifier,
              w.isVisible, !w.isMiniaturized, w.attachedSheet == nil,
              !isHiddenOrHasHiddenAncestor, visibleRect == bounds,
              w.occlusionState.contains(.visible) else { throw Block.target }
        let id = BindingID(bundle: bundle, pid: ProcessInfo.processInfo.processIdentifier,
                           window: w.windowNumber, instance: instance)
        let rect = w.convertToScreen(convert(bounds, to: nil))
        return Surface(identity: id, frame: rect, focused: NSApp.isActive && w.isKeyWindow &&
                       w.firstResponder === self, trusted: true)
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
            state.x = x
            state.y = y
            state.marks += 1
        case let .hold(key, _):
            guard state.held == key else { throw Block.execution }
            state.taps += 1
        case .clearBoard: throw Block.forbidden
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
