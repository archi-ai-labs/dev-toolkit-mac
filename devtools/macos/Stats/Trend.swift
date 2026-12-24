import Foundation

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
    /// Memory is judged by macOS, not by how much is in use: it fills memory on purpose, so 80% is an ordinary day.
    /// 1 normal, 2 warning, 4 critical; nil when macOS does not say.
    static func of(pressure: Int?) -> Level {
        guard let p = pressure else { return .normal }
        return p >= 4 ? .hot : p >= 2 ? .warm : .normal
    }
}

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
