import Carbon.HIToolbox

/// Global hotkey via Carbon RegisterEventHotKey.
/// The app only receives this exact key combo — no keyboard monitoring,
/// no Input Monitoring permission, nothing keylogger-shaped.
final class HotKey {
    private static let signature: OSType = 0x434C_5354 // 'CLST'
    private static var handlers: [UInt32: () -> Void] = [:]
    /// Only for keys that are held down: called when they are let go.
    private static var releases: [UInt32: () -> Void] = [:]
    private static var eventHandlerInstalled = false

    private let id: UInt32
    private var ref: EventHotKeyRef?

    /// keyCode: kVK_* constant. modifiers: Carbon flags, e.g. controlKey | optionKey.
    /// Returns nil when the combo is already taken by another app.
    init?(id: UInt32, keyCode: UInt32, modifiers: UInt32, released: (() -> Void)? = nil, handler: @escaping () -> Void) {
        self.id = id
        guard HotKey.installEventHandlerIfNeeded() else { return nil }

        var hotKeyRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: HotKey.signature, id: id)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr, let hotKeyRef else { return nil }
        ref = hotKeyRef
        HotKey.handlers[id] = handler
        HotKey.releases[id] = released
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        HotKey.handlers[id] = nil
        HotKey.releases[id] = nil
    }

    private static func installEventHandlerIfNeeded() -> Bool {
        if eventHandlerInstalled { return true }
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(event,
                                        EventParamName(kEventParamDirectObject),
                                        EventParamType(typeEventHotKeyID),
                                        nil,
                                        MemoryLayout<EventHotKeyID>.size,
                                        nil,
                                        &hotKeyID)
            guard err == noErr, hotKeyID.signature == HotKey.signature else { return OSStatus(eventNotHandledErr) }
            if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
                guard let released = HotKey.releases[hotKeyID.id] else { return OSStatus(eventNotHandledErr) }
                released()
                return noErr
            }
            guard let handler = HotKey.handlers[hotKeyID.id] else { return OSStatus(eventNotHandledErr) }
            handler()
            return noErr
        }, 2, &specs, nil, nil)
        eventHandlerInstalled = (status == noErr)
        return eventHandlerInstalled
    }
}
