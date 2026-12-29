import Carbon

/// Register just one chord. No keyboard event tap or keystroke stream.
@MainActor final class GlobalStop: StopKey {
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private var callback: (() -> Void)?
    private static let signature: OSType = 0x534B5953

    func install(_ stop: @escaping () -> Void) throws {
        guard handler == nil, hotKey == nil else { throw Refusal.denied }
        callback = stop
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event = event, let context = context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                  id.signature == 0x534B5953, id.id == 1 else { return OSStatus(eventNotHandledErr) }
            Unmanaged<GlobalStop>.fromOpaque(context).takeUnretainedValue().callback?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr, RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(controlKey | optionKey | cmdKey),
            EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &hotKey) == noErr
        else { remove(); throw Refusal.denied }
    }

    func remove() {
        callback = nil
        if let key = hotKey { UnregisterEventHotKey(key); hotKey = nil }
        if let h = handler { RemoveEventHandler(h); handler = nil }
    }
}
