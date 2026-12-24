import Foundation

/// The limits a person sets for what is in use right now (Health › Limits), as every colour outside Health reads them: the
/// strip, the menu bar item, the right-click panel, System, Overview and the buddy's answers. One number per measure, kept in
/// mac-health.json (HealthThresholds); this is the copy in memory. The page has the same defaults in `M` (index.html).
struct LiveLimits: Equatable {
    /// Both count from the number itself: 85 warns at 85%.
    struct Pair: Equatable {
        var warn: Double, bad: Double, on = true
        func level(_ v: Double?, lowIsWorse: Bool = false) -> Level {
            guard on, let v else { return .normal }
            func past(_ l: Double) -> Bool { lowIsWorse ? v <= l : v >= l }
            return past(bad) ? .hot : past(warn) ? .warm : .normal
        }
    }
    /// Percent of memory in use, of the startup disk in use, of the processor at work, and of charge left on the battery.
    var memory = Pair(warn: 85, bad: 95), disk = Pair(warn: 80, bad: 90), cpu = Pair(warn: 80, bad: 95), battery = Pair(warn: 20, bad: 10)
    static let standard = LiveLimits()
    /// The ones in force. Set on the main thread, when the app starts and whenever the file changes.
    nonisolated(unsafe) static var now = LiveLimits()
}

/// Whether something is wrong; drives the colour of numbers and charts in the menu.
///
/// Never by how busy a chip is: 100% for a while is work, not a fault. The same limits as CPU_KEYS and GPU_KEYS on the
/// page (index.html), which now/test/machinepages.test.js compares.
enum Level: Int, Comparable {
    case normal, warm, hot
    static func < (a: Level, b: Level) -> Bool { a.rawValue < b.rawValue }

    static let chipHeat = (warm: 95.0, hot: 105.0), ssdHeat = (warm: 70.0, hot: 80.0), queue = (warm: 1.5, hot: 3.0)

    static func of(_ v: Double?, _ limit: (warm: Double, hot: Double)) -> Level {
        guard let v else { return .normal }
        return v >= limit.hot ? .hot : v >= limit.warm ? .warm : .normal
    }
    /// macOS's own word on slowing the Mac down because of heat: 0 no, 1 slightly warm, 2 serious, 3 critical.
    static func of(thermal: Int) -> Level { thermal >= 3 ? .hot : thermal >= 2 ? .warm : .normal }
    /// queue: work waiting for each core, over 15 minutes.
    static func cpu(queue q: Double?, celsius: Double?, thermal: Int) -> Level { max(of(q, queue), of(celsius, chipHeat), of(thermal: thermal)) }
    static func gpu(celsius: Double?, thermal: Int) -> Level { max(of(celsius, chipHeat), of(thermal: thermal)) }
    /// Memory: the worse of how much is in use and macOS's own word, which may come earlier (1 normal, 2 warning,
    /// 4 critical; nil when macOS does not say). The same as memLv on the page.
    static func memory(used: Double?, pressure: Int?) -> Level {
        let p = pressure ?? 1
        return max(LiveLimits.now.memory.level(used), p >= 4 ? .hot : p >= 2 ? .warm : .normal)
    }
    /// Claude's week, by pace and not by how much is used: 85% on the last day is on time. The same rule as quotaLv on
    /// the page. `exhaustMs`: NOW's word on when it runs out, nil when it lasts until the reset. Red: used up, or gone
    /// within a day with more than 6% of the week (ten hours, NOW's STUCK_FRAC) still to wait. NOW cannot tell the pace
    /// yet (`known` false): only then the percent decides.
    static func quota(used: Double?, exhaustMs: Double?, known: Bool, elapsed: Double?) -> Level {
        guard let used else { return .normal }
        if used >= 100 { return .hot }
        guard known else { return used >= 80 ? .warm : .normal }
        guard let ms = exhaustMs else { return .normal }
        let week = 7 * 864e5, wait = elapsed.map { (1 - $0) * week - ms } ?? week
        return ms < 864e5 && wait > 0.06 * week ? .hot : .warm
    }
}

/// A level as separate blocks: how many of `count` are lit. Something in use lights at least one, and only a full one lights them all.
func litBlocks(_ share: Double, of count: Int) -> Int { share <= 0 ? 0 : share >= 1 ? count : min(max(Int((share * Double(count)).rounded()), 1), count - 1) }

/// Fixed-size history of percentages (oldest first), for the CPU sparkline.
struct History: Equatable {
    let capacity: Int
    private(set) var values: [Double] = []

    init(capacity: Int) {
        precondition(capacity > 0, "capacity must be > 0")
        self.capacity = capacity
    }

    mutating func append(_ percent: Double) {
        values.append(min(max(percent, 0), 100))
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
}

extension MemoryInfo {
    /// Share of total RAM for App, Wired, Compressed, Cache (in that order), each 0…1.
    /// Clamped so the bar never overflows even if the kernel numbers overshoot `total`.
    var segments: [Double] {
        guard total > 0 else { return [0, 0, 0, 0] }
        var remaining = 1.0
        return [app, wired, compressed, cached].map { bytes in
            let share = min(Double(bytes) / Double(total), remaining)
            remaining = max(remaining - share, 0)
            return share
        }
    }
}
