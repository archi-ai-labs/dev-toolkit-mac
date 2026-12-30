import AppKit
import Carbon.HIToolbox

/// ⌘C pressed twice. What counts is the key going down, not the clipboard: many apps write it more than once for one copy, and a menu
/// or a program writes it without any key. Pure; tested in Tests/Copy.
struct CopyDouble {
    /// From one press to the next, the time macOS itself gives a double click unless somebody changed it.
    static let window = 0.5
    private var down = false, first: Double?

    /// `c`: ⌘ and C are down, and no other modifier key. The time of the first press, once the second one comes.
    mutating func feed(c: Bool, at now: Double) -> Double? {
        defer { down = c }
        guard c, !down else { return nil }   // held down, it is one press however long
        if let was = first, now - was <= Self.window { first = nil; return was }   // a third press begins again
        first = now
        return nil
    }
    /// What was pressed so far does not count.
    mutating func forget() { first = nil }
    /// A second press may still come.
    func isOpen(at now: Double) -> Bool { down || first.map { now - $0 <= Self.window } ?? false }
}

/// Tells of ⌘C pressed twice, without a permission and without coming between the keys and the app in front: macOS says, when asked,
/// which modifier keys are down and whether one given key is. Only C is asked about, and only while ⌘ is down.
@MainActor final class CopyKeys {
    /// With the time of the first press.
    var onDouble: (Double) -> Void = { _ in }
    /// While Dev Buddy presses ⌘C itself.
    var isDeaf = false { didSet { double.forget() } }
    private var double = CopyDouble(), timer: Timer?, fast = false
    private var key = CopyKeys.keyOfC(), layout: NSObjectProtocol?

    /// `key`: tests listen for a key that does nothing.
    func start(key: CGKeyCode? = nil) {
        guard timer == nil else { return }
        if let key { self.key = key } else {
            self.key = Self.keyOfC()
            layout = DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.key = Self.keyOfC() }
            }
        }
        look(fast: false)
    }
    func stop() {
        timer?.invalidate(); timer = nil; double = CopyDouble()
        if let layout { DistributedNotificationCenter.default().removeObserver(layout) }
        layout = nil
    }

    /// 25 looks a second for ⌘, which is down well before C; 100 while it is, and for the moment in which the second press may come.
    private func look(fast: Bool) {
        timer?.invalidate(); self.fast = fast
        let t = Timer(timeInterval: fast ? 0.01 : 0.04, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        t.tolerance = fast ? 0.001 : 0.008
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func look() {
        let now = ProcessInfo.processInfo.systemUptime
        let mods = CGEventSource.flagsState(.combinedSessionState).intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]), command = mods == .maskCommand
        let first = double.feed(c: command && CGEventSource.keyState(.combinedSessionState, key: key), at: now)
        let busy = command || double.isOpen(at: now)
        if busy != fast { look(fast: busy) }
        if let first, !isDeaf { onDouble(first) }
    }

    /// Where C is on the keyboard in use, with ⌘ down (Dvorak has it elsewhere).
    static func keyOfC() -> CGKeyCode {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), let p = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return CGKeyCode(kVK_ANSI_C) }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw in
            guard let table = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return CGKeyCode(kVK_ANSI_C) }
            return (0..<CGKeyCode(51)).first { code in
                var dead: UInt32 = 0, n = 0, out = [UniChar](repeating: 0, count: 4)
                return UCKeyTranslate(table, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8) & 0xFF, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &out) == noErr
                    && n == 1 && out[0] == 0x63
            } ?? CGKeyCode(kVK_ANSI_C)
        }
    }
}
