import Foundation

/// What Health warns about and a person can set: the raw value is the key of its alert, so what was sent stays known.
/// The limits themselves live in HealthThresholds (mac-health.json), one store for the app, launchd and `mac-health`.
/// Not here, on purpose: a failing SSD and a battery that needs service always warn. Pure. Tested in Tests/Health.
enum HealthMeasure: String, CaseIterable, Codable {
    case batteryCapacity = "bat.capacity", batteryTemp = "bat.temp", charge = "bat.limit"
    case batteryLow = "bat.low"
    case disk = "disk.used", ssdWrite = "ssd.write", ssdWear = "ssd.wear"
    case memory = "mem.used", cpu = "cpu.busy", swap = "swap.used", swapOut = "swap.out", app = "proc.ram", growth = "proc.grow", uptime

    /// Limits that make sense at all. Anything outside is a slip of the finger, a damaged file or a confused AI.
    var range: ClosedRange<Double> {
        switch self {
        case .batteryCapacity, .charge: 50...100
        case .batteryTemp: 25...60
        case .batteryLow: 1...80
        case .memory, .disk, .cpu: 10...100
        case .ssdWrite: 10...2000
        case .ssdWear: 1...10
        case .swap, .app: 1...128
        case .swapOut: 1...500
        case .growth: 0.5...32
        case .uptime: 1...90
        }
    }
    /// One notch of the slider, and what suggestions are rounded to.
    var step: Double { switch self { case .ssdWrite: 10; case .growth: 0.5; default: 1 } }
    var lowIsWorse: Bool { self == .batteryCapacity || self == .batteryLow }
    /// What is in use right now: colours everywhere (LiveLimits), and no alert or notification of its own.
    var live: Bool { [.memory, .disk, .cpu, .batteryLow].contains(self) }
    /// Counts from the limit itself, not only past it.
    var atLeast: Bool { live || self == .ssdWear }
    /// Wear on the battery and the SSD cannot be undone: a suggestion may be stricter than the standard limit, never looser.
    var lasting: Bool { [.batteryCapacity, .batteryTemp, .charge, .ssdWear].contains(self) }
    /// For the AI, in plain words.
    var meaning: String {
        switch self {
        case .batteryCapacity: "battery capacity left, % of new"
        case .batteryTemp: "battery temperature, degrees C"
        case .batteryLow: "battery charge left while not plugged in, %, lowest of the day"
        case .disk: "startup disk in use, %"
        case .memory: "memory in use, %"
        case .cpu: "processor at work, %"
        case .charge: "battery charge while plugged in for hours, %"
        case .ssdWrite: "written to the SSD, GB per day"
        case .ssdWear: "SSD wear added in a week, %"
        case .swap: "swap in use, GB"
        case .swapOut: "memory moved out to swap, GB per day"
        case .app: "memory of the largest app, GB"
        case .growth: "memory one app kept gaining, reading after reading, within an hour, GB (a model loaded in one step does not count)"
        case .uptime: "days since the last restart"
        }
    }

    func past(_ v: Double, _ limit: Double) -> Bool { v == limit ? atLeast : lowIsWorse ? v < limit : v > limit }
    /// The nearest limit that can be kept: whole where the unit is whole, else one decimal.
    func rounded(_ v: Double) -> Double {
        switch self {
        case .batteryCapacity, .charge, .ssdWear, .uptime, .memory, .disk, .cpu, .batteryLow: v.rounded()
        default: (v * 10).rounded() / 10
        }
    }
}

/// The two limits of one measure, and whether it warns.
struct HealthLimit: Equatable {
    var warn: Double, bad: Double, on = true

    /// Both in range, and serious lies beyond attention.
    func fits(_ m: HealthMeasure) -> Bool {
        warn.isFinite && bad.isFinite && m.range.contains(warn) && m.range.contains(bad) && (m.lowIsWorse ? bad < warn : bad > warn)
    }
    func level(_ m: HealthMeasure, _ v: Double) -> HealthAlert.Level? {
        !on ? nil : m.past(v, bad) ? .bad : m.past(v, warn) ? .warn : nil
    }
}

extension HealthThresholds {
    subscript(_ m: HealthMeasure) -> HealthLimit {
        get {
            let (w, b): (Double, Double) = switch m {
            case .batteryCapacity: (Double(batteryCapacityPercent), Double(batteryCapacitySeriousPercent))
            case .batteryTemp: (batteryTempC, batteryTempSeriousC)
            case .charge: (Double(chargeAbovePercent), Double(chargeAboveSeriousPercent))
            case .batteryLow: (Double(batteryLowPercent), Double(batteryLowSeriousPercent))
            case .disk: (Double(diskUsedPercent), Double(diskUsedSeriousPercent))
            case .memory: (Double(memoryUsedPercent), Double(memoryUsedSeriousPercent))
            case .cpu: (Double(cpuPercent), Double(cpuSeriousPercent))
            case .ssdWrite: (ssdWriteGBPerDay, ssdWriteSeriousGBPerDay)
            case .ssdWear: (Double(ssdWearPercentPerWeek), Double(ssdWearSeriousPercentPerWeek))
            case .swap: (swapUsedGB, swapUsedSeriousGB)
            case .swapOut: (swapOutGBPerDay, swapOutSeriousGBPerDay)
            case .app: (procFootprintGB, procFootprintSeriousGB)
            case .growth: (procGrowthGBPerHour, procGrowthSeriousGBPerHour)
            case .uptime: (Double(uptimeDays), Double(uptimeSeriousDays))
            }
            return HealthLimit(warn: w, bad: b, on: !off.contains(m.rawValue))
        }
        set {
            let w = newValue.warn, b = newValue.bad
            switch m {
            case .batteryCapacity: batteryCapacityPercent = Int(w); batteryCapacitySeriousPercent = Int(b)
            case .batteryTemp: batteryTempC = w; batteryTempSeriousC = b
            case .charge: chargeAbovePercent = Int(w); chargeAboveSeriousPercent = Int(b)
            case .batteryLow: batteryLowPercent = Int(w); batteryLowSeriousPercent = Int(b)
            case .disk: diskUsedPercent = Int(w); diskUsedSeriousPercent = Int(b)
            case .memory: memoryUsedPercent = Int(w); memoryUsedSeriousPercent = Int(b)
            case .cpu: cpuPercent = Int(w); cpuSeriousPercent = Int(b)
            case .ssdWrite: ssdWriteGBPerDay = w; ssdWriteSeriousGBPerDay = b
            case .ssdWear: ssdWearPercentPerWeek = Int(w); ssdWearSeriousPercentPerWeek = Int(b)
            case .swap: swapUsedGB = w; swapUsedSeriousGB = b
            case .swapOut: swapOutGBPerDay = w; swapOutSeriousGBPerDay = b
            case .app: procFootprintGB = w; procFootprintSeriousGB = b
            case .growth: procGrowthGBPerHour = w; procGrowthSeriousGBPerHour = b
            case .uptime: uptimeDays = Int(w); uptimeSeriousDays = Int(b)
            }
            off.removeAll { $0 == m.rawValue }
            if !newValue.on { off.append(m.rawValue); off.sort() }
        }
    }

    /// The part that every colour in the app reads.
    var live: LiveLimits {
        func pair(_ m: HealthMeasure) -> LiveLimits.Pair { let l = self[m]; return .init(warn: l.warn, bad: l.bad, on: l.on) }
        return LiveLimits(memory: pair(.memory), disk: pair(.disk), cpu: pair(.cpu), battery: pair(.batteryLow))
    }

    /// With limits from the page, by measure. nil when any of them is unknown, incomplete or makes no sense: all or none.
    func taking(_ set: [String: Any]) -> HealthThresholds? {
        var t = self
        for (k, v) in set {
            guard let m = HealthMeasure(rawValue: k), let d = v as? [String: Any], let w = d["warn"] as? Double, let b = d["bad"] as? Double,
                  let on = d["on"] as? Bool, HealthLimit(warn: w, bad: b).fits(m) else { return nil }
            let l = HealthLimit(warn: m.rounded(w), bad: m.rounded(b), on: on)
            guard l.fits(m) else { return nil }
            t[m] = l
        }
        return t
    }

    /// The limit a file may hold after an edit by hand or some damage, made usable. What was asked for "attention" wins:
    /// files from before there was a second limit name only that one, and "serious" moves out of its way.
    mutating func mend() {
        let standard = HealthThresholds()
        off = Array(Set(off).filter { HealthMeasure(rawValue: $0) != nil }).sorted()
        for m in HealthMeasure.allCases {
            var l = self[m]; let s = standard[m], lo = m.range.lowerBound, hi = m.range.upperBound
            l.warn = m.rounded(min(max(l.warn, lo), hi)); l.bad = m.rounded(min(max(l.bad, lo), hi))
            if !l.fits(m) {
                l.bad = m.rounded(min(max(l.warn * s.bad / s.warn, lo), hi))
                if !l.fits(m) { l.bad = m.lowIsWorse ? lo : hi; l.warn = m.lowIsWorse ? max(l.warn, lo + m.step) : min(l.warn, hi - m.step) }
            }
            self[m] = l
        }
        repeatHours = min(max(repeatHours, 1), 24 * 30)
        intervalMinutes = min(max(intervalMinutes, 5), 24 * 60)
    }
}

// MARK: This Mac's own days

extension HealthRules {
    struct Point: Equatable { var day: String, value: Double }
    /// Fewer readings than this (three hours awake) say little about a day, so it is not counted.
    static let fullDay = 12
    /// Fewer days than this say little about a Mac, so nothing is suggested from them.
    static let enoughDays = 7

    /// For every measure, one number a day: the worst it was, counted just as the alert counts it. So "over the limit on
    /// 3 of 9 days" is how often it would have warned.
    static func habits(_ h: [HealthSample], calendar: Calendar = .current) -> [HealthMeasure: [Point]] {
        let f = DateFormatter(); f.calendar = calendar; f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let keys = h.map { f.string(from: Date(timeIntervalSince1970: $0.ts)) }
        let count = Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +)
        var worst: [HealthMeasure: [String: Double]] = [:]
        func note(_ m: HealthMeasure, _ i: Int, _ v: Double?) {
            guard let v, v.isFinite, count[keys[i]]! >= fullDay else { return }
            let was = worst[m]?[keys[i]]
            worst[m, default: [:]][keys[i]] = was.map { m.lowIsWorse ? min($0, v) : max($0, v) } ?? v
        }
        var swapped = 0.0, sums: [Double] = []          // swapped out since the first reading
        var dayAgo = 0, twoHours = 0, unplugged = -1
        let withSSD = h.indices.filter { h[$0].ssd != nil }
        var ssdDay = 0, ssdWeek = 0
        for i in h.indices {
            let s = h[i]
            if i > 0 { swapped += swapOutDelta(h[i - 1], s) }
            sums.append(swapped)
            while h[dayAgo].ts < s.ts - day { dayAgo += 1 }
            while h[twoHours].ts < s.ts - 2 * hour { twoHours += 1 }
            note(.memory, i, s.memUsedPercent); note(.disk, i, s.diskUsedPercent)
            note(.swap, i, s.swapUsed / gib)
            note(.app, i, s.topRAM.map(\.footprint).max().map { $0 / gib })
            note(.uptime, i, (s.ts - s.bootTime) / day)
            // A rate from less than a quarter of a day is mostly chance.
            if s.ts - h[dayAgo].ts >= day / 4 { note(.swapOut, i, (swapped - sums[dayAgo]) / gib / ((s.ts - h[dayAgo].ts) / day)) }
            if let g = growth(h, i) { note(.growth, i, g) }
            if s.battery?.onAC != true { unplugged = i }
            if let b = s.battery {
                note(.batteryCapacity, i, b.maxCapacity.map(Double.init)); note(.batteryTemp, i, b.tempC)
                if !b.onAC { note(.batteryLow, i, Double(b.percent)) }
                if unplugged < twoHours, i > twoHours, s.ts - h[twoHours].ts >= hour { note(.charge, i, Double(b.percent)) }
            }
            if let z = s.ssd {
                while h[withSSD[ssdDay]].ts < s.ts - day { ssdDay += 1 }
                while h[withSSD[ssdWeek]].ts < s.ts - 7 * day { ssdWeek += 1 }
                let a = h[withSSD[ssdDay]], w = h[withSSD[ssdWeek]]
                if s.ts - a.ts >= day / 4, z.unitsWritten >= a.ssd!.unitsWritten {
                    note(.ssdWrite, i, (z.unitsWritten - a.ssd!.unitsWritten) * ssdUnit / gb / ((s.ts - a.ts) / day))
                }
                note(.ssdWear, i, Double(max(0, z.percentUsed - w.ssd!.percentUsed)))
            }
        }
        // The last 30 calendar days, as the charts show them.
        let first = h.last.flatMap { calendar.date(byAdding: .day, value: -29, to: Date(timeIntervalSince1970: $0.ts)) }.map(f.string) ?? ""
        return worst.compactMapValues { d in
            let days = d.keys.filter { $0 >= first }.sorted()
            return days.isEmpty ? nil : days.map { Point(day: $0, value: d[$0]!) }
        }
    }

    /// The reading an hour before number `i`, as the leak warning compares it.
    private static func hourBefore(_ h: [HealthSample], _ i: Int) -> Int? {
        var j = i - 1
        while j >= 0, h[i].ts - h[j].ts < 50 * 60 { j -= 1 }
        return j >= 0 && h[i].ts - h[j].ts <= 90 * 60 ? j : nil
    }
    /// The processes that kept growing over that hour, and by how many GB an hour. A leak climbs reading after reading and
    /// gives nothing back. An app that loads something large (an AI model) takes one step up and then holds; the same
    /// size later is the same thing loaded again. Neither is a leak. Too few readings to tell (the Mac slept): nothing.
    static func growing(_ h: [HealthSample], _ i: Int) -> [(proc: HealthSample.Proc, perHour: Double)] {
        guard let j = hourBefore(h, i), i - j >= 3 else { return [] }
        let hours = (h[i].ts - h[j].ts) / hour
        func size(_ k: Int, _ key: String) -> Double? { h[k].topRAM.first { $0.key == key }?.footprint }
        return h[i].topRAM.compactMap { p in
            guard let was = size(j, p.key), p.footprint > was else { return nil }
            let gain = p.footprint - was, seen = (j...i).compactMap { size($0, p.key) }
            let steps = zip(seen, seen.dropFirst()).map { ($1 - $0) / gain }
            guard steps.filter({ $0 > 0.05 }).count >= 3, steps.max()! <= 0.6, steps.min()! >= -0.1, steps.last! > 0.05 else { return nil }
            // It was this large before within the day and gave the memory back by itself.
            var k = j, low = was
            while k > 0, h[i].ts - h[k - 1].ts <= day {
                k -= 1
                guard let v = size(k, p.key) else { continue }
                if v >= p.footprint, v - low >= gain / 2 { return nil }
                low = min(low, v)
            }
            return (p, gain / gib / hours)
        }
    }
    /// The most one process kept gaining in that hour, GB. nil: nothing to compare with.
    static func growth(_ h: [HealthSample], _ i: Int) -> Double? {
        hourBefore(h, i) == nil ? nil : growing(h, i).map(\.perHour).max() ?? 0
    }

    /// The number each alert looks at right now.
    static func current(_ h: [HealthSample]) -> [HealthMeasure: Double] {
        guard let s = h.last else { return [:] }
        let d = derive(h)
        var out: [HealthMeasure: Double] = [.swap: s.swapUsed / gib, .uptime: max(0, (s.ts - s.bootTime) / day)]
        out[.memory] = s.memUsedPercent; out[.disk] = s.diskUsedPercent
        if let b = s.battery, !b.onAC { out[.batteryLow] = Double(b.percent) }
        out[.app] = s.topRAM.map(\.footprint).max().map { $0 / gib }
        out[.growth] = growth(h, h.count - 1)
        out[.swapOut] = d.swapOutGBPerDay; out[.ssdWrite] = d.ssdWriteGBPerDay
        out[.batteryCapacity] = s.battery?.maxCapacity.map(Double.init); out[.batteryTemp] = s.battery?.tempC
        // Counted only while it has been plugged in for hours, as the alert does.
        let plugged = h.filter { s.ts - $0.ts <= 2 * hour }
        if let b = s.battery, let first = plugged.first, s.ts - first.ts >= hour, plugged.allSatisfy({ $0.battery?.onAC == true }) { out[.charge] = Double(b.percent) }
        if let z = s.ssd, let a = h.first(where: { $0.ssd != nil && s.ts - $0.ts <= 7 * day })?.ssd { out[.ssdWear] = Double(max(0, z.percentUsed - a.percentUsed)) }
        return out
    }
}
