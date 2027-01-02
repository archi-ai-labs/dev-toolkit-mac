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

    private let id: UInt32, keyCode: UInt32, modifiers: UInt32
    private var ref: EventHotKeyRef?

    // Let go of for a while, all at once (Tools/StepBack.swift): the keys then go to the app in front. One made meanwhile is
    // tried, so its maker hears whether it is free, and waits like the rest.
    private struct Weak { weak var key: HotKey? }
    private static var all: [Weak] = [], paused = false
    /// Held down just now: letting go would not be heard any more.
    private static var down: Set<UInt32> = []

    static func pause() {
        guard !paused else { return }
        paused = true
        for id in down { releases[id]?() }
        down = []
        all.forEach { $0.key?.drop() }
    }
    static func resume() {
        paused = false   // also called once more a little later: one that could not be had at first is tried again
        all.removeAll { $0.key == nil }
        all.forEach { _ = $0.key?.grab() }
    }
    private func drop() { if let ref { UnregisterEventHotKey(ref) }; ref = nil }
    private func grab() -> Bool {
        guard ref == nil else { return true }
        return RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: HotKey.signature, id: id), GetApplicationEventTarget(), 0, &ref) == noErr && ref != nil
    }

    /// keyCode: kVK_* constant. modifiers: Carbon flags, e.g. controlKey | optionKey.
    /// Returns nil when the combo is already taken by another app.
    init?(id: UInt32, keyCode: UInt32, modifiers: UInt32, released: (() -> Void)? = nil, handler: @escaping () -> Void) {
        self.id = id; self.keyCode = keyCode; self.modifiers = modifiers
        guard HotKey.installEventHandlerIfNeeded(), grab() else { return nil }
        if HotKey.paused { drop() }
        HotKey.all.removeAll { $0.key == nil }
        HotKey.all.append(Weak(key: self))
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
                HotKey.down.remove(hotKeyID.id)
                guard let released = HotKey.releases[hotKeyID.id] else { return OSStatus(eventNotHandledErr) }
                released()
                return noErr
            }
            guard let handler = HotKey.handlers[hotKeyID.id] else { return OSStatus(eventNotHandledErr) }
            if HotKey.releases[hotKeyID.id] != nil { HotKey.down.insert(hotKeyID.id) }
            handler()
            return noErr
        }, 2, &specs, nil, nil)
        eventHandlerInstalled = (status == noErr)
        return eventHandlerInstalled
    }
}
