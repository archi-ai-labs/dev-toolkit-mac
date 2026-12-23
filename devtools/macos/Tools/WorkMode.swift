import Foundation

// Work mode, the parts that need no root and no live system: display modes and how one is picked, the values saved
// before Remote and how they come back, the root commands of each switch, and reading `pmset` / `ifconfig` output.
// The live side (CoreGraphics, the admin prompt, the screen saver preference, the menu and Settings) is
// Tools/WorkModeSystem.swift.

/// One display mode: size in points, size in pixels, refresh rate.
struct DisplayMode: Equatable, Codable {
    var width: Int
    var height: Int
    var pixelWidth: Int
    var pixelHeight: Int
    var refresh: Double

    /// 1 = every point is one pixel (non-Retina), 2 = Retina.
    var scale: Int { width > 0 ? max(1, Int((Double(pixelWidth) / Double(width)).rounded())) : 1 }
    var pixels: Int { pixelWidth * pixelHeight }
    var hz: Int { Int(refresh.rounded()) }

    /// Stored in settings: `1920x1200@1x@60`.
    var id: String { "\(width)x\(height)@\(scale)x@\(hz)" }
    var label: String {
        "\(width) × \(height)" + (scale > 1 ? " Retina" : "") + (refresh > 0 ? " · \(hz) Hz" : "")
    }

    /// The target that `id` names. Pixels follow from points × scale.
    init?(id: String) {
        let parts = id.split(separator: "@")
        guard parts.count == 3, parts[1].hasSuffix("x"),
              let scale = Int(parts[1].dropLast()), scale > 0,
              let hz = Double(parts[2]) else { return nil }
        let size = parts[0].split(separator: "x")
        guard size.count == 2, let w = Int(size[0]), let h = Int(size[1]), w > 0, h > 0 else { return nil }
        self.init(width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale, refresh: hz)
    }

    init(width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refresh: Double) {
        self.width = width; self.height = height; self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight; self.refresh = refresh
    }

    func sameSize(_ o: DisplayMode) -> Bool { width == o.width && height == o.height && scale == o.scale }
}

enum ModePick {
    /// The default Remote target: non-Retina 1920 × 1200 at 60 Hz.
    static let remoteDefault = "1920x1200@1x@60"
    /// The fallback never goes narrower than this, in points.
    static let fallbackMinWidth = 1600

    /// The mode with `target`'s points and scale and the closest refresh rate (`exact`). When the display has none,
    /// the non-Retina mode with the fewest pixels that is at least 1600 points wide, again at the closest refresh.
    static func pick(_ modes: [DisplayMode], _ target: DisplayMode) -> (mode: DisplayMode, exact: Bool)? {
        if let m = closest(modes.filter { $0.sameSize(target) }, target.refresh) { return (m, true) }
        let wide = modes.filter { $0.scale == 1 && $0.width >= fallbackMinWidth }
        guard let fewest = wide.map(\.pixels).min() else { return nil }
        return closest(wide.filter { $0.pixels == fewest }, target.refresh).map { ($0, false) }
    }

    /// The saved mode when it is still there; nil otherwise (the caller then uses the display's default).
    static func restore(_ modes: [DisplayMode], _ saved: DisplayMode) -> DisplayMode? {
        closest(modes.filter { $0.sameSize(saved) }, saved.refresh)
    }

    /// Among the display's default modes (CoreGraphics marks them), the one with the highest refresh rate.
    static func fallbackDefault(_ defaults: [DisplayMode]) -> DisplayMode? {
        defaults.max { ($0.refresh, $0.pixels) < ($1.refresh, $1.pixels) }
    }

    /// One row per size and whole refresh rate, for Settings: widest first, non-Retina before Retina, fastest first.
    /// 59.94 and 60 Hz are one row (the one closest to a whole number stays).
    static func choices(_ modes: [DisplayMode]) -> [DisplayMode] {
        var byID: [String: DisplayMode] = [:]
        for m in modes {
            if let have = byID[m.id], abs(have.refresh - Double(have.hz)) <= abs(m.refresh - Double(m.hz)) { continue }
            byID[m.id] = m
        }
        return byID.values.sorted { ($1.width, $1.height, $0.scale, $1.refresh) < ($0.width, $0.height, $1.scale, $0.refresh) }
    }

    private static func closest(_ modes: [DisplayMode], _ refresh: Double) -> DisplayMode? {
        // On a tie (59.94 vs 60.06 around 60) the faster one wins; a 0 Hz target means "the fastest".
        modes.min { a, b in
            let da = refresh > 0 ? abs(a.refresh - refresh) : -a.refresh, db = refresh > 0 ? abs(b.refresh - refresh) : -b.refresh
            return da != db ? da < db : a.refresh > b.refresh
        }
    }
}

/// The idle screen saver: `idleTime` in com.apple.screensaver, for this user on this Mac. It starts after that many
/// seconds and then macOS locks. In the file: `"not set"`, a number, or the digits as text.
enum IdleTime: Equatable, Codable {
    case notSet            // no key: macOS uses its default, 20 minutes
    case seconds(Int)
    case text(String)      // `defaults write … idleTime 600` without -int stores text; it goes back as text

    /// What Remote writes.
    static let never = IdleTime.seconds(0)

    /// The Mac does not start the screen saver by itself.
    var isNever: Bool {
        switch self {
        case .notSet: false
        case .seconds(let n): n == 0
        case .text(let s): Int(s) == 0
        }
    }

    /// From the preference itself. nil: something else is stored there, which could not be put back exactly.
    init?(preference value: Any?) {
        guard let value else { self = .notSet; return }
        if let s = value as? String, Int(s) != nil { self = .text(s); return }
        guard let n = value as? NSNumber, CFGetTypeID(n) == CFNumberGetTypeID(), !CFNumberIsFloatType(n) else { return nil }
        self = .seconds(n.intValue)
    }

    /// For the preference; nil deletes the key.
    var preference: Any? {
        switch self {
        case .notSet: nil
        case .seconds(let n): n
        case .text(let s): s
        }
    }

    private static let notSetMark = "not set"
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Int.self) { self = .seconds(n); return }
        let s = try c.decode(String.self)
        self = s == Self.notSetMark ? .notSet : .text(s)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .notSet: try c.encode(Self.notSetMark)
        case .seconds(let n): try c.encode(n)
        case .text(let s): try c.encode(s)
        }
    }
}

/// The values from before Remote, kept on disk until Normal puts them back, so a restart in between loses nothing.
struct WorkSaved: Codable, Equatable {
    var display: DisplayMode?
    /// Which display `display` belongs to (vendor-model-serial). Restored only on that display.
    var displayKey: String?
    var sleepDisabled: Bool
    var awdlUp: Bool
    /// Low Power Mode on battery and on power, saved only when Eco turned it on.
    var lowPowerBattery: Int?
    var lowPowerAC: Int?
    /// The idle screen saver from before. nil: never recorded (a file from before Remote touched it), so Normal leaves it.
    var idleTime: IdleTime?
    var since: Date

    var eco: Bool { lowPowerBattery != nil || lowPowerAC != nil }
}

/// What the Mac reports now (no root needed).
struct WorkReading: Equatable {
    var sleepDisabled: Bool
    var awdlUp: Bool?             // nil: no awdl0 on this Mac
    var lowPower: Bool            // the current power source
    var lowPowerBattery: Int?
    var lowPowerAC: Int?
    var display: DisplayMode?
    var displayKey: String?
    var sharing: Bool             // screensharingd is running
    var idleTime: IdleTime?       // nil: not readable
    var displaySleep: Int?        // minutes until the display turns off, on the current power source; 0 = never
}

enum WorkPlan {
    static let pmset = "/usr/bin/pmset", ifconfig = "/sbin/ifconfig"

    /// The values to keep when Remote is switched on. A second Remote keeps the first one's values, so Normal still goes
    /// back to how the Mac was before; only the Low Power values follow Eco (added when it turns on, dropped when off).
    /// `stopLock`: this switch also stops the idle screen saver, so its value is kept too.
    static func remember(existing: WorkSaved?, now: WorkReading, eco: Bool, stopLock: Bool = true, at date: Date = Date()) -> WorkSaved {
        var saved = existing ?? WorkSaved(display: now.display, displayKey: now.displayKey, sleepDisabled: now.sleepDisabled,
                                          awdlUp: now.awdlUp ?? true, since: date)
        if eco, !saved.eco { saved.lowPowerBattery = now.lowPowerBattery ?? 0; saved.lowPowerAC = now.lowPowerAC ?? 0 }
        if !eco { saved.lowPowerBattery = nil; saved.lowPowerAC = nil }
        if stopLock { saved.idleTime = idleToKeep(saved.idleTime, now: now.idleTime) }
        return saved
    }

    /// Which idle time Normal goes back to. In Remote, 0 is what Dev Buddy wrote, so the value kept first stays. Anything
    /// else was set by the user after that: it is their latest choice and takes its place.
    static func idleToKeep(_ kept: IdleTime?, now: IdleTime?) -> IdleTime? {
        guard let now else { return kept }
        return kept == nil || now != .never ? now : kept
    }

    /// What Normal writes; nil: leave the preference alone. Only our own 0 is replaced: a user who set another time while
    /// in Remote keeps it.
    static func idleToRestore(_ kept: IdleTime?, now: IdleTime?) -> IdleTime? {
        guard let kept, now == .never, kept != .never else { return nil }
        return kept
    }

    /// The root commands for Remote, as one line. Eco off after Eco on puts Low Power back.
    /// `awdl: false` on a Mac without awdl0: its ifconfig step would fail the whole line.
    static func remoteScript(existing: WorkSaved?, eco: Bool, awdl: Bool = true) -> String {
        var c = ["\(pmset) -a disablesleep 1"]
        if awdl { c.append("\(ifconfig) awdl0 down") }
        if eco { c.append("\(pmset) -a lowpowermode 1") }
        else if let saved = existing { c += lowPowerBack(saved) }
        return c.joined(separator: " && ")
    }

    /// The root commands for Normal. Without saved values: lid sleep on, AWDL up, Low Power left alone.
    static func normalScript(_ saved: WorkSaved?, awdl: Bool = true) -> String {
        var c = ["\(pmset) -a disablesleep \(saved?.sleepDisabled == true ? 1 : 0)"]
        if awdl, saved?.awdlUp ?? true { c.append("\(ifconfig) awdl0 up") }
        if let saved { c += lowPowerBack(saved) }
        return c.joined(separator: " && ")
    }

    static let awdlOffScript = "\(ifconfig) awdl0 down"

    private static func lowPowerBack(_ s: WorkSaved) -> [String] {
        var c: [String] = []
        if let b = s.lowPowerBattery { c.append("\(pmset) -b lowpowermode \(b == 0 ? 0 : 1)") }
        if let a = s.lowPowerAC { c.append("\(pmset) -c lowpowermode \(a == 0 ? 0 : 1)") }
        return c
    }
}

/// Reads the text `pmset` and `ifconfig` print.
enum WorkParse {
    /// `pmset -g`: `SleepDisabled 1` is printed only while lid sleep is off.
    static func sleepDisabled(_ pmset: String) -> Bool { value(pmset, "SleepDisabled") == 1 }

    /// `pmset -g`: Low Power Mode of the power source in use.
    static func lowPower(_ pmset: String) -> Bool { value(pmset, "lowpowermode") == 1 }

    /// `pmset -g`: minutes until the display turns off; 0 = never.
    static func displaySleep(_ pmset: String) -> Int? { value(pmset, "displaysleep") }

    /// `pmset -g custom`: Low Power Mode per source.
    static func lowPowerBySource(_ custom: String) -> (battery: Int?, ac: Int?) {
        var battery: Int?, ac: Int?, section = ""
        for line in custom.split(separator: "\n") {
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") { section = String(line); continue }
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard words.count == 2, words[0] == "lowpowermode", let n = Int(words[1]) else { continue }
            if section.hasPrefix("Battery") { battery = n } else if section.hasPrefix("AC") { ac = n }
        }
        return (battery, ac)
    }

    /// `ifconfig awdl0`: up when its flags hold UP. nil when there is no such interface.
    static func interfaceUp(_ ifconfig: String) -> Bool? {
        guard let open = ifconfig.firstIndex(of: "<"), let close = ifconfig[open...].firstIndex(of: ">"),
              ifconfig.hasPrefix("awdl0:") else { return nil }
        return ifconfig[ifconfig.index(after: open)..<close].split(separator: ",").contains("UP")
    }

    private static func value(_ text: String, _ key: String) -> Int? {
        for line in text.split(separator: "\n") {
            let words = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if words.count >= 2, words[0] == key { return Int(words[1]) }
        }
        return nil
    }
}

/// `work-mode.json`: the saved values while in Remote; no file means Normal.
struct WorkStore {
    let url: URL

    func load() -> WorkSaved? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try? d.decode(WorkSaved.self, from: data)
    }

    @discardableResult
    func save(_ saved: WorkSaved) -> Bool {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? e.encode(saved) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    func clear() { try? FileManager.default.removeItem(at: url) }
}

/// How the admin prompt ended.
enum RootOutcome: Equatable { case ok, cancelled, failed(String) }

/// The idle screen saver preference. The real one is `IdlePreference.live` in WorkModeSystem.swift; tests pass their own.
struct IdlePreference {
    var read: () -> IdleTime?
    /// True only when the value is there afterwards.
    var write: (IdleTime) -> Bool
}

/// The steps that follow the admin prompt: the saved file and the idle screen saver, in an order that never leaves the
/// lock off with nothing saved. The file is written before the lock is stopped, and removed only after it is back.
struct WorkSwitch {
    /// `lockOnce`: the preference is back, but loginwindow drops its idle timer when it reads 0 and was only seen to start
    /// it again after an unlock (measured on macOS 26.6).
    enum Lock: Equatable { case fine, notStopped, notRestored, lockOnce }
    let store: WorkStore
    let idle: IdlePreference

    /// Remote or Custom. Unless the root step worked, nothing is written.
    func remote(after outcome: RootOutcome, existing: WorkSaved?, before: WorkReading, eco: Bool, stopLock: Bool,
                at date: Date = Date()) -> (saved: WorkSaved?, lock: Lock) {
        guard outcome == .ok else { return (existing, .fine) }
        var now = before
        now.idleTime = idle.read()   // again: the password prompt can stay open for long
        let keep = WorkPlan.remember(existing: existing, now: now, eco: eco, stopLock: stopLock, at: date)
        let onDisk = store.save(keep)
        return (keep, !stopLock || (onDisk && stop(now.idleTime)) ? .fine : .notStopped)
    }

    /// Normal. When the lock can't be put back the file stays, so choosing Normal again tries again.
    func normal(after outcome: RootOutcome, existing: WorkSaved?) -> (saved: WorkSaved?, lock: Lock) {
        guard outcome == .ok else { return (existing, .fine) }
        if let back = WorkPlan.idleToRestore(existing?.idleTime, now: idle.read()), !idle.write(back) { return (existing, .notRestored) }
        store.clear()
        // Also when the user set a time meanwhile: the timer went with our 0.
        return (nil, existing?.idleTime != nil && idle.read()?.isNever == false ? .lockOnce : .fine)
    }

    /// Only the lock, while already in Remote: the button for a Mac that was in Remote before this existed, or whose
    /// user set a time since. No root.
    func stopLock(existing: WorkSaved) -> (saved: WorkSaved, lock: Lock) {
        let now = idle.read()
        var keep = existing
        keep.idleTime = WorkPlan.idleToKeep(existing.idleTime, now: now)
        guard now != nil, store.save(keep) else { return (existing, .notStopped) }
        return (keep, stop(now) ? .fine : .notStopped)
    }

    /// An unreadable value could not be put back, so it is left alone.
    private func stop(_ now: IdleTime?) -> Bool {
        guard let now else { return false }
        return now == .never || idle.write(.never)
    }
}
