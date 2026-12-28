import Foundation

/// How much Dev Buddy moves by itself. When the Mac is in trouble it draws less, and all of it again when the Mac is well
/// (Personal: Settings › Experimental › Effects). Never less: warnings, notifications, what answers a click, the terminal.
enum Ease: Int, Comparable {
    /// `less`: nothing repeats or strolls by itself. `least`: the buddy and the pointer companion hold still too.
    case full, less, least
    static func < (a: Ease, b: Ease) -> Bool { a.rawValue < b.rawValue }
    var name: String { switch self { case .full: "full"; case .less: "less"; case .least: "least" } }

    /// The one in force, for everything that draws. Set on the main thread in Tools/EaseBridge.swift, read anywhere.
    nonisolated(unsafe) static var now = Ease.full
}

/// What the person chose. It never goes against macOS' own Reduce Motion, which every place asks for itself.
enum EaseChoice: String, CaseIterable {
    case auto, full, less
    static let key = "effects"
    static func load(_ d: UserDefaults = .standard) -> EaseChoice { d.string(forKey: key).flatMap(EaseChoice.init) ?? .auto }
    func save(_ d: UserDefaults = .standard) { d.set(rawValue, forKey: Self.key) }
}

/// Decides how much to draw from the readings the app takes anyway. No system calls, no clock of its own. Tested in Tests/main.swift.
struct EaseOff: Equatable {
    struct Reading {
        var cpu: Double?, queue: Double?, celsius: Double?, thermal = 0
        var memory: Double?, pressure: Int?
        var lowPower = false
    }
    enum Cause: String { case heat, memory, cpu, power }

    /// Trouble has to last this long, and calm this long, so nothing goes back and forth.
    static let rise = 20.0, fall = 180.0
    /// Readings further apart than this (the Mac slept) do not add up to "lasting".
    static let gap = 30.0
    /// The processor's percent is smoothed over about this long: it jumps from one reading to the next.
    static let smooth = 4.0

    /// What the Mac asks for, after the waiting. `shown` adds the person's own wishes.
    private(set) var level = Ease.full
    /// Why it was lowered; stays until everything is back.
    private(set) var cause: Cause?
    /// Lowered, but the trouble is over: it waits out the calm minutes.
    private(set) var calming = false
    /// "Turn back on" was pressed: everything is drawn until this trouble is over.
    private(set) var waived = false
    private var busy: Double?, last: Double?
    private var worse: (since: Double, to: Ease)?, better: (since: Double, to: Ease)?

    static func == (a: EaseOff, b: EaseOff) -> Bool { a.level == b.level && a.cause == b.cause && a.calming == b.calming && a.waived == b.waived }

    /// The person's choice: lower early. A long queue counts on its own, though a hard ordinary day stands there too.
    /// The same limits as every colour in the app (Level, LiveLimits). A processor that is only busy is work: less, never least.
    static func wants(_ r: Reading) -> (ease: Ease, cause: Cause?, atOnce: Bool) {
        func ease(_ l: Level) -> Ease { l == .hot ? .least : l == .warm ? .less : .full }
        let heat = ease(max(Level.of(r.celsius, Level.chipHeat), Level.of(thermal: r.thermal)))
        let memory = ease(Level.memory(used: r.memory, pressure: r.pressure))
        let cpu = max(ease(Level.of(r.queue, Level.queue)), min(ease(LiveLimits.now.cpu.level(r.cpu)), .less))
        let all: [(Ease, Cause)] = [(heat, .heat), (memory, .memory), (cpu, .cpu), (r.lowPower ? .less : .full, .power)]
        let top = all.map(\.0).max()!
        guard top > .full else { return (.full, nil, false) }
        // macOS already slows the Mac down, or says memory is about to run out; Low Power Mode is somebody's wish.
        let atOnce = r.thermal >= 2 || (r.pressure ?? 1) >= 4 || r.lowPower && top == .less
        return (top, all.first { $0.0 == top }!.1, atOnce)
    }

    mutating func read(_ r: Reading, now: Double) {
        let dt = last.map { now - $0 } ?? 0
        last = now
        if dt > Self.gap { worse = nil; better = nil; busy = nil }
        var r = r
        if let c = r.cpu { busy = busy.map { $0 + (c - $0) * (1 - exp(-max(0, dt) / Self.smooth)) } ?? c }
        r.cpu = r.cpu == nil ? nil : busy
        let w = Self.wants(r)
        calming = level > .full && w.ease == .full
        if w.ease > level {
            better = nil
            // The mildest it was all along: a peak at the end does not count for the whole time.
            worse = worse.map { ($0.since, min($0.to, w.ease)) } ?? (now, w.ease)
            if w.atOnce { level = w.ease; cause = w.cause; worse = nil }
            else if let t = worse, now - t.since >= Self.rise { level = t.to; cause = w.cause; worse = nil }
        } else if w.ease < level {
            worse = nil
            better = better.map { ($0.since, max($0.to, w.ease)) } ?? (now, w.ease)
            if let t = better, now - t.since >= Self.fall {
                level = t.to; better = nil
                if level == .full { cause = nil; waived = false; calming = false }
            }
        } else { worse = nil; better = nil; if let c = w.cause { cause = c } }
    }

    /// "Turn back on", for this time.
    mutating func waive() { if level > .full { waived = true } }

    func shown(_ choice: EaseChoice) -> Ease {
        switch choice {
        case .full: .full
        case .less: max(.less, waived ? .full : level)
        case .auto: waived ? .full : level
        }
    }
    /// Whether the pages say that effects were lowered: only when the Mac did it, not when the person chose it.
    func says(_ choice: EaseChoice) -> Bool { choice == .auto && !waived && level > .full }
}
