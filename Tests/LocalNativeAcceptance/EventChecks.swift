import AppKit

/// Serialization checks only. No NSApplication, window, queue or system posting.
@main enum EventChecks {
    static func main() {
        let point = CGPoint(x: 280, y: 195), token: Int64 = 87654321
        let raw = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown,
                          mouseCursorPosition: point, mouseButton: .left)!
        precondition(NSEvent(cgEvent: raw)?.windowNumber == 0)
        for window in [37, 123] {
            guard let pair = LocalMouseEvents.make(window: window, pointInWindow: point, token: token) else { fatalError("pair") }
            for (cg, type) in [(pair.down, NSEvent.EventType.leftMouseDown), (pair.up, .leftMouseUp)] {
                let received = NSEvent(cgEvent: cg)!
                precondition(received.windowNumber == window && received.type == type)
                precondition(received.locationInWindow == point)
                precondition(received.clickCount == 1 && received.modifierFlags.isEmpty)
                precondition(cg.getIntegerValueField(.eventSourceUserData) == token)
            }
            precondition(pair.down.getIntegerValueField(.mouseEventNumber) == pair.up.getIntegerValueField(.mouseEventNumber))
        }
        precondition(LocalMouseEvents.make(window: 0, pointInWindow: point, token: token) == nil)
        precondition(LocalMouseEvents.make(window: 3, pointInWindow: CGPoint(x: CGFloat.nan,y: 0), token: token) == nil)
        precondition(LocalMouseEvents.make(window: 3, pointInWindow: point, token: 0) == nil)
        print("PASS AppKit mouse pair roundtrip: exact window, local coordinates, token, event number, type and invalid arguments. No system events.")
    }
}
