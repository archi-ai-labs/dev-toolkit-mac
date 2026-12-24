import Foundation

/// What Dev Buddy itself uses, worked out from readings of its own processes a few seconds apart. Pure: `AppMemory.reading`
/// takes the readings, tests hand in their own. The parts are the ones of Settings › Usage: app, panel, widget, server, health.
struct UseMeter {
    struct Proc: Equatable {
        var pid: Int32, part: String, bytes: UInt64
        /// Seconds of processor time since it began, and that of the children it has already let go of.
        var cpu: Double, children: Double = 0
        /// When it began, seconds since 1970.
        var began: Double
        /// Started by another process of the same part: when it ends, its time shows up in that one's `children`.
        var child = false
    }
    struct Point: Equatable { var at: Double, cpu: Double, bytes: UInt64, parts: [String: Double] = [:] }
    struct Part: Equatable {
        var bytes: UInt64 = 0
        var cpu: Double?
    }

    /// Two minutes of readings, for the little charts.
    static let keeps = 120.0
    /// More than half a core for a whole minute, or more memory than this, is worth a word.
    static let busy = 50.0, busyFor = 60.0, large: UInt64 = 800 << 20
    /// A reading this long after the last one starts over: the page was closed in between.
    static let gap = 12.0

    private(set) var parts: [String: Part] = [:]
    private(set) var points: [Point] = []
    private var last: (at: Double, procs: [Int32: Proc])?

    /// 100 is one core kept busy. nil until there are two readings to compare.
    var cpu: Double? { let all = parts.values.compactMap(\.cpu); return all.isEmpty ? nil : all.reduce(0, +) }
    var bytes: UInt64 { parts.values.reduce(0) { $0 + $1.bytes } }

    mutating func take(_ procs: [Proc], at: Double) {
        if let l = last, at - l.at > Self.gap || at <= l.at { last = nil; points = [] }
        var now: [String: Part] = [:]
        for p in procs { now[p.part, default: Part()].bytes += p.bytes }
        let seen = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
        if let l = last {
            var used: [String: Double] = [:]
            for p in procs {
                let was = l.procs[p.pid].flatMap { $0.began == p.began ? $0 : nil }
                // One that began since the last reading did all its work since then; one only noticed now has no start to count from.
                if let was { used[p.part, default: 0] += p.cpu - was.cpu + p.children - was.children } else if p.began >= l.at - 1 { used[p.part, default: 0] += p.cpu + p.children }
            }
            // A child that ended was counted while it ran, and its parent now has the same time again.
            for (pid, p) in l.procs where p.child && seen[pid]?.began != p.began { used[p.part, default: 0] -= p.cpu + p.children }
            for k in now.keys { now[k]?.cpu = max(0, used[k] ?? 0) / (at - l.at) * 100 }
        }
        parts = now; last = (at, seen)
        if let cpu { points.append(Point(at: at, cpu: cpu, bytes: bytes, parts: parts.compactMapValues(\.cpu))) }
        points.removeAll { at - $0.at > Self.keeps }
    }

    /// The last ten seconds, as shares of the whole Mac's processor: the same measure as the list of busiest apps
    /// (AppLoad), so the tile and that list agree. A part that was not running then is absent.
    func shares(cores: Int) -> (cpu: Double, parts: [String: Double])? {
        guard let end = points.last?.at, cores > 0 else { return nil }
        let some = points.filter { end - $0.at < 10 }, whole = Double(some.count * cores)
        let names = Set(some.flatMap(\.parts.keys)).intersection(parts.keys)
        return (some.map(\.cpu).reduce(0, +) / whole, Dictionary(uniqueKeysWithValues: names.map { n in (n, some.compactMap { $0.parts[n] }.reduce(0, +) / whole) }))
    }

    /// "cpu", "memory", both or neither.
    var high: [String] {
        var out: [String] = []
        if let end = points.last?.at, let first = points.first?.at, end - first >= Self.busyFor - 5 {
            let minute = points.filter { end - $0.at <= Self.busyFor }
            if minute.map(\.cpu).reduce(0, +) / Double(minute.count) > Self.busy { out.append("cpu") }
        }
        if bytes > Self.large { out.append("memory") }
        return out
    }
}

/// Shortcuts pressed and texts translated in the last seven days, from the usage log.
enum HandsCount {
    static func week(_ events: [[String: Any]], end: Date, calendar: Calendar = .current) -> [[String: Any]] {
        let today = calendar.startOfDay(for: end)
        return (0..<7).reversed().compactMap { back -> [String: Any]? in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today), let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let from = day.timeIntervalSince1970 * 1000, to = next.timeIntervalSince1970 * 1000
            var keys = 0, translations = 0
            for e in events {
                guard let t = (e["t"] as? NSNumber)?.doubleValue, t >= from, t < to, let name = e["e"] as? String else { continue }
                if name.hasPrefix("hotkey.") { keys += 1 } else if name == "translate.engine", e["ok"] as? Bool == true { translations += 1 }
            }
            return ["at": from, "keys": keys, "translations": translations]
        }
    }
}
