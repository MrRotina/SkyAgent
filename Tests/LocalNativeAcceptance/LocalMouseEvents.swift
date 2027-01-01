import AppKit

/// Construct a process-posted mouse pair with AppKit's window association.
/// Does not enqueue, dispatch or post either event.
enum LocalMouseEvents {
    static func make(window: Int, pointInWindow: CGPoint, token: Int64) -> (down: CGEvent, up: CGEvent)? {
        guard window > 0, token > 0, pointInWindow.x.isFinite, pointInWindow.y.isFinite else { return nil }
        let number = Int(token % Int64(Int32.max - 1)) + 1
        let timestamp = ProcessInfo.processInfo.systemUptime
        func event(_ type: NSEvent.EventType, pressure: Float) -> CGEvent? {
            guard let local = NSEvent.mouseEvent(with: type, location: pointInWindow,
                    modifierFlags: [], timestamp: timestamp, windowNumber: window, context: nil,
                    eventNumber: number, clickCount: 1, pressure: pressure),
                  local.windowNumber == window, let cg = local.cgEvent else { return nil }
            cg.setIntegerValueField(.eventSourceUserData, value: token)
            return cg
        }
        guard let down = event(.leftMouseDown, pressure: 1),
              let up = event(.leftMouseUp, pressure: 0) else { return nil }
        return (down, up)
    }
}
