import AppKit
import Carbon

/// Dispatch only within this process. No keystrokes and no target application.
@main @MainActor enum StopChecks {
    static func dispatch(_ signature: OSType, _ number: UInt32) {
        var event: EventRef?
        precondition(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                                 GetCurrentEventTime(), 0, &event) == noErr)
        guard let e = event else { fatalError("event creation") }
        defer { ReleaseEvent(e) }
        var id = EventHotKeyID(signature: signature, id: number)
        precondition(SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       MemoryLayout<EventHotKeyID>.size, &id) == noErr)
        _ = SendEventToEventTarget(e, GetApplicationEventTarget())
    }
    static func main() throws {
        _ = NSApplication.shared
        let stop = GlobalStop()
        defer { stop.remove() }
        var calls = 0
        try stop.install { calls += 1; stop.remove() }
        dispatch(0, 1)
        dispatch(0x534B5953, 2)
        precondition(calls == 0)
        dispatch(0x534B5953, 1)
        precondition(calls == 1)
        dispatch(0x534B5953, 1)
        precondition(calls == 1)
        try stop.install { calls += 1 }
        dispatch(0x534B5953, 1)
        precondition(calls == 2)
        print("PASS Carbon registration, in-process callback, ID filtering, removal and re-registration. Hardware routing not tested.")
    }
}
