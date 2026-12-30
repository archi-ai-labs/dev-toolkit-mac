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

/// The same where macOS does not say whether C is down: it says so only to an app with Accessibility or Input Monitoring, and to
/// any other that the key is up. Everybody is told the modifier keys, how many keys went down and up, and the clipboard's count. So a
/// key with ⌘ was C when the clipboard changed after it, and both presses have to show that. Pure; tested in Tests/Copy.
struct CopyDoubleCount {
    struct Look: Equatable {
        /// ⌘ and no other modifier key.
        var command: Bool
        /// Keys that went down and up since the Mac started, and how often the clipboard changed.
        var downs: UInt32, ups: UInt32, board: Int
    }
    /// An app may take this long to write what the second press copies.
    static let writes = 1.0
    private struct Press { var at: Double, ups: UInt32, board: Int }
    /// `sure`: a key went up since the first press. macOS may leave that out while ⌘ is down, and then a key held down looks the same
    /// until it counts once more, `quiet` later at most.
    private struct Second { var since: Double, press: Press, sure: Bool }
    private var last: Look?, first: Press?, second: Second?, held: Press?
    /// Longer than a key held down waits before it counts again.
    var quiet = 0.14

    /// The time of the first press, once the second one has changed the clipboard too.
    mutating func feed(_ n: Look, at now: Double) -> Double? {
        defer { last = n }
        guard let was = last else { return nil }
        if n.downs != was.downs { pressed(n, was, now) }
        guard let s = second else { return nil }
        if n.board != s.press.board, s.sure || n.ups != s.press.ups || now - s.press.at > quiet { second = nil; return s.since }
        if now - s.press.at > Self.writes { second = nil }
        return nil
    }
    private mutating func pressed(_ n: Look, _ was: Look, _ now: Double) {
        let press = Press(at: now, ups: n.ups, board: was.board)
        if let h = held, h.ups == n.ups, now - h.at <= quiet { held = press; return }
        held = nil
        if let s = second, !s.sure, s.press.ups == n.ups, now - s.press.at <= quiet { second = nil; first = nil; held = press; return }
        second = nil
        guard n.command else { first = nil; return }
        // A first press that changed nothing was another key: ⌘A, then ⌘C.
        if let f = first, now - f.at <= CopyDouble.window, was.board != f.board {
            first = nil; second = Second(since: f.at, press: press, sure: n.ups != f.ups)
        } else { first = press }
    }
    mutating func forget() { last = nil; first = nil; second = nil; held = nil }
    func isOpen(at now: Double) -> Bool { second != nil || first.map { now - $0.at <= CopyDouble.window } ?? false }
}

/// Tells of ⌘C pressed twice, without a permission and without coming between the keys and the app in front. Where macOS lets this app
/// ask whether a key is down, only C is asked about, and only while ⌘ is down; elsewhere CopyDoubleCount.
@MainActor final class CopyKeys {
    /// With the time of the first press.
    var onDouble: (Double) -> Void = { _ in }
    /// While Dev Buddy presses ⌘C itself.
    var isDeaf = false { didSet { double.forget(); count.forget() } }
    private var double = CopyDouble(), count = CopyDoubleCount(), mayAsk = false, asked = -10.0, timer: Timer?, fast = false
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
        timer?.invalidate(); timer = nil; double = CopyDouble(); count = CopyDoubleCount()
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
        if now - asked > 5 {   // the permission may be given or taken away meanwhile; asking shows nothing
            asked = now
            let may = AXIsProcessTrusted() || CGPreflightListenEventAccess()
            if may != mayAsk { mayAsk = may; double = CopyDouble(); count.forget() }
            count.quiet = min(NSEvent.keyRepeatInterval, 0.4) + 0.05
        }
        let first = mayAsk ? double.feed(c: command && CGEventSource.keyState(.combinedSessionState, key: key), at: now)
            : count.feed(.init(command: command, downs: CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown),
                               ups: CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyUp), board: NSPasteboard.general.changeCount), at: now)
        let busy = command || (mayAsk ? double.isOpen(at: now) : count.isOpen(at: now))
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
