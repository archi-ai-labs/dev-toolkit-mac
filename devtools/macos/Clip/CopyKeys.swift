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
/// any other that the key is up. Everybody is told the modifier keys, the clipboard's count and how many keys went down. That last
/// number is exact, and a key held down counts once, but macOS brings it up to date only every half second. So the clipboard comes
/// first: it changed twice under ⌘, too far apart for one copy written twice. Then the number has to say that there were two
/// keys, half a second later at most. Pure; tested in Tests/Copy, also on numbers written down from real presses.
struct CopyDoubleCount {
    struct Look: Equatable {
        /// ⌘ and no other modifier key.
        var command: Bool
        /// Keys that went down since the Mac started, and how often the clipboard changed.
        var downs: UInt32, board: Int
    }
    /// Changes closer than this are one copy, written in several steps.
    static let steps = 0.06
    /// From the key to the change of the clipboard, ⌘ perhaps up by then.
    static let writes = 0.25
    /// How late the number of keys may be, and a little more.
    static let late = 0.56
    private var last: Look?, command = -10.0, changed = -10.0
    /// The number of keys and since when, back to `writes` ago.
    private var keys: [(at: Double, downs: UInt32)] = []
    private var first: (at: Double, downs: UInt32)?, second: (at: Double, since: Double, downs: UInt32)?

    /// The time of the first copy, once it is certain that there was a second press.
    mutating func feed(_ n: Look, at now: Double) -> Double? {
        defer { last = n }
        if n.command { command = now }
        guard let was = last else { keys = [(now, n.downs)]; return nil }
        if n.downs != was.downs { keys.append((now, n.downs)) }
        while keys.count > 1, keys[1].at <= now - Self.writes { keys.removeFirst() }
        if n.board != was.board {
            let step = now - changed < Self.steps
            changed = now
            if !step, second == nil {
                if now - command > Self.writes { first = nil }   // no ⌘: a menu or a program
                else if let f = first, now - f.at <= CopyDouble.window { first = nil; second = (now, f.at, f.downs) }
                else { first = (now, keys[0].downs) }
            }
        }
        guard let s = second else { return nil }
        if n.downs &- s.downs >= 2 { second = nil; return s.since }
        // One key only: held down, or the app wrote again.
        if now - s.at > Self.late { second = nil }
        return nil
    }
    /// What was pressed so far does not count.
    mutating func forget() { self = Self() }
    func isOpen(at now: Double) -> Bool { second != nil || now - command <= Self.writes || first.map { now - $0.at <= CopyDouble.window } ?? false }
}

/// Dev Buddy's own ⌘C (SelectionGrabber) taken out of those numbers, so that only the user's presses are left. While it reads, the
/// clipboard stands still; the key it pressed is taken off when macOS has counted it, up to half a second later. Pure; tested in Tests/Copy.
struct OwnCopy {
    private var downs: UInt32 = 0, board = 0, reading: Int?
    /// Pressed and not counted yet: the number at that time, how many, and when.
    private var owed: (seen: UInt32, n: UInt32, at: Double)?

    mutating func begin(downs seen: UInt32, board: Int, at now: Double) {
        settle(seen, at: now)
        owed = (seen, (owed?.n ?? 0) + 1, now); reading = board
    }
    /// `kept`: what is there now is the user's copy; otherwise it is what was there before.
    mutating func end(board now: Int, kept: Bool) {
        guard let was = reading else { return }
        reading = nil; board += max(0, now - was - (kept ? 1 : 0))
    }
    mutating func without(_ n: CopyDoubleCount.Look, at now: Double) -> CopyDoubleCount.Look {
        settle(n.downs, at: now)
        return .init(command: n.command, downs: n.downs &- downs, board: (reading ?? n.board) - board)
    }
    private mutating func settle(_ seen: UInt32, at now: Double) {
        guard let o = owed else { return }
        if seen != o.seen { downs &+= o.n; owed = nil } else if now - o.at > CopyDoubleCount.late { owed = nil }   // it was never counted
    }
}

/// What macOS says of the keys and the clipboard; tests make it up. `hands`: only the keys under somebody's fingers, without
/// those that a program pressed.
struct CopySense {
    var mayAsk: () -> Bool = { AXIsProcessTrusted() || CGPreflightListenEventAccess() }
    /// ⌘ and no other modifier key.
    var command: (_ hands: Bool) -> Bool = {
        CGEventSource.flagsState($0 ? .hidSystemState : .combinedSessionState).intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]) == .maskCommand
    }
    var c: (_ hands: Bool, _ key: CGKeyCode) -> Bool = { CGEventSource.keyState($0 ? .hidSystemState : .combinedSessionState, key: $1) }
    var downs: () -> UInt32 = { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }
    var board: () -> Int = { NSPasteboard.general.changeCount }
}

/// Tells of ⌘C pressed twice, without a permission and without coming between the keys and the app in front. Where macOS lets this app
/// ask whether a key is down, only C is asked about, and only while ⌘ is down; elsewhere CopyDoubleCount.
@MainActor final class CopyKeys {
    /// With the time of the first press.
    var onDouble: (Double) -> Void = { _ in }
    var sense = CopySense()
    /// Tests put made-up numbers here; the app then goes by them alone.
    static var made: (() -> CopyDoubleCount.Look)?
    private var double = CopyDouble(), count = CopyDoubleCount(), mayAsk = false, asked = -10.0, timer: Timer?, fast = false
    private var key = CopyKeys.keyOfC(), layout: NSObjectProtocol?
    /// Dev Buddy's own ⌘C: when, and what it changed. For `ownTime` after it only the hands count; macOS shows it among all keys.
    private var own = OwnCopy(), ownAt = -10.0
    private static let ownTime = 0.1
    /// When the user last pressed ⌘C.
    private var pressed = -10.0, cDown = false, lastBoard: Int?, commandAt = -10.0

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
    /// Looks now, also between two looks of the timer and when it does not run.
    private func look() {
        let now = ProcessInfo.processInfo.systemUptime, made = Self.made?(), hands = now - ownAt < Self.ownTime
        let command = made?.command ?? sense.command(hands)
        if now - asked > 5 {   // the permission may be given or taken away meanwhile; asking shows nothing
            asked = now
            let may = made == nil && sense.mayAsk()
            if may != mayAsk { mayAsk = may; double = CopyDouble(); count.forget() }
        }
        let first: Double?
        if mayAsk {
            let c = command && sense.c(hands, key)
            if c, !cDown { pressed = now }
            cDown = c
            first = double.feed(c: c, at: now)
        } else {
            let n = own.without(made ?? .init(command: command, downs: sense.downs(), board: sense.board()), at: now)
            if command { commandAt = now }
            if let lastBoard, n.board != lastBoard, now - commandAt <= CopyDoubleCount.writes { pressed = now }
            lastBoard = n.board
            first = count.feed(n, at: now)
        }
        let busy = command || made != nil || (mayAsk ? double.isOpen(at: now) : count.isOpen(at: now))
        if timer != nil, busy != fast { look(fast: busy) }
        if let first { onDouble(first) }
    }

    // MARK: Around Dev Buddy's own ⌘C

    /// Whether the user pressed ⌘C in the last `time` seconds.
    func pressed(within time: Double) -> Bool { look(); return ProcessInfo.processInfo.systemUptime - pressed < time }
    /// Right before Dev Buddy presses ⌘C.
    func ownBegins() {
        look()
        ownAt = ProcessInfo.processInfo.systemUptime
        own.begin(downs: Self.made?().downs ?? sense.downs(), board: sense.board(), at: ownAt)
    }
    /// Whether the user copied too since then, with the clipboard at `before` at the start. Where macOS does not say that C is down:
    /// ⌘ was, and the clipboard changed more than once, or too late for Dev Buddy's own press.
    func userCopied(since before: Int) -> Bool {
        look()
        if mayAsk { return pressed > ownAt }
        let now = ProcessInfo.processInfo.systemUptime, changes = sense.board() - before
        return commandAt > ownAt && now - commandAt <= CopyDoubleCount.writes && (changes > 1 || changes == 1 && now - ownAt > CopyDoubleCount.writes)
    }
    /// The clipboard is as it stays: `kept`, with the user's copy, or as it was before.
    func ownEnds(kept: Bool) { own.end(board: sense.board(), kept: kept); look() }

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
