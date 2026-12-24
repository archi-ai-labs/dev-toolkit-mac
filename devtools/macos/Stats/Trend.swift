import Foundation

/// How loaded a resource is; drives the colour of numbers and charts in the menu.
enum Level: Equatable {
    case normal, warm, hot

    static let warmPercent: Double = 70
    static let hotPercent: Double = 90

    static func of(_ percent: Double) -> Level {
        percent >= hotPercent ? .hot : percent >= warmPercent ? .warm : .normal
    }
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
