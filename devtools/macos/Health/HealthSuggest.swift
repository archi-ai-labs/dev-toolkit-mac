import Foundation

/// Limits suggested for this Mac, from its own days (HealthRules.habits). Only numbers and the names of measures are ever
/// put in front of an AI, and its answer is checked here before anyone sees it. Nothing here changes a limit.
/// Pure. Tested in Tests/Health.
enum HealthSuggest {
    struct Pick: Equatable { var measure: HealthMeasure, warn: Double, bad: Double }
    enum Bad: Error { case nonsense }

    typealias Days = [HealthMeasure: [HealthRules.Point]]

    /// The numbers of one measure, as a person would tell them: the usual day, the worst, how often it warned.
    struct Fact: Codable, Equatable {
        var measure: String, meaning: String, worse: String
        var now: Double?, days: Int, low: Double, usual: Double, high: Double, days_over_attention: Int
        var attention: Double, serious: Double, default_attention: Double, default_serious: Double
        var allowed_from: Double, allowed_to: Double
    }
    struct Facts: Codable, Equatable { var use: String, ram_gb: Int, measures: [Fact] }
    private struct Answer: Decodable { struct Item: Decodable { var measure: String, attention: Double, serious: Double }; var limits: [Item] }

    static func tidy(_ v: Double) -> Double { (v * 10).rounded() / 10 }
    /// The value `share` of the days stayed at or under.
    static func at(_ share: Double, _ v: [Double]) -> Double {
        let s = v.sorted(); return s[min(s.count - 1, max(0, Int((share * Double(s.count)).rounded(.up)) - 1))]
    }

    /// Measures with enough days of their own; the others keep their limits.
    static func known(_ days: Days) -> [HealthMeasure] {
        HealthMeasure.allCases.filter { (days[$0]?.count ?? 0) >= HealthRules.enoughDays }
    }

    /// `server`: a Mac that runs day and night, else a personal one.
    static func facts(_ days: Days, now: [HealthMeasure: Double], _ t: HealthThresholds, ramGB: Int, server: Bool) -> Facts {
        let standard = HealthThresholds()
        return Facts(use: server ? "server" : "personal", ram_gb: ramGB, measures: known(days).map { m in
            let v = days[m]!.map(\.value), l = t[m], s = standard[m]
            return Fact(measure: m.rawValue, meaning: m.meaning, worse: m.lowIsWorse ? "lower" : "higher", now: now[m].map(tidy),
                        days: v.count, low: tidy(v.min()!), usual: tidy(at(0.5, v)), high: tidy(v.max()!),
                        days_over_attention: v.filter { m.past($0, l.warn) }.count, attention: l.warn, serious: l.bad,
                        default_attention: s.warn, default_serious: s.bad, allowed_from: m.range.lowerBound, allowed_to: m.range.upperBound)
        })
    }
    /// Exactly what is sent, also shown before sending.
    static func text(_ f: Facts) -> String {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .prettyPrinted]
        return (try? e.encode(f)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    static let system = """
    You set warning limits for one Mac from its own daily readings. For each measure you get its lowest, usual and highest day, on how many days it passed the attention limit, the limits now and the default ones.
    Pick "attention" so that an ordinary day of this Mac stays quiet and an unusual one is told; pick "serious" clearly beyond it. For battery and SSD wear, never be looser than the default.
    Leave out measures whose limits already fit. Stay between allowed_from and allowed_to. Where worse is "higher", serious must be above attention; where worse is "lower", below it.
    Answer with JSON only, no other words: {"limits":[{"measure":"<name as given>","attention":<number>,"serious":<number>}]}
    """

    /// The answer of an AI. Throws when any part of it makes no sense: an unknown or repeated measure, a number out of range,
    /// serious not beyond attention. What is well formed but does not follow from this Mac's days is left out.
    static func read(_ answer: String, _ days: Days, _ t: HealthThresholds) throws -> [Pick] {
        guard answer.utf8.count < 40_000, let a = answer.firstIndex(of: "{"), let b = answer.lastIndex(of: "}"), a < b,
              let j = try? JSONDecoder().decode(Answer.self, from: Data(answer[a...b].utf8)) else { throw Bad.nonsense }
        var seen = Set<HealthMeasure>(), out: [Pick] = []
        for i in j.limits {
            guard let m = HealthMeasure(rawValue: i.measure), seen.insert(m).inserted,
                  HealthLimit(warn: i.attention, bad: i.serious).fits(m) else { throw Bad.nonsense }
            let p = Pick(measure: m, warn: m.rounded(i.attention), bad: m.rounded(i.serious))
            guard HealthLimit(warn: p.warn, bad: p.bad).fits(m) else { throw Bad.nonsense }
            if follows(p, days) { out.append(p) }
        }
        return changed(out, t)
    }

    /// Whether this Mac's days bear it out: it must not warn on more than half of them, nor lie so far off that it never could.
    static func follows(_ p: Pick, _ days: Days) -> Bool {
        let m = p.measure, s = HealthThresholds()[m], v = (days[m] ?? []).map(\.value)
        guard v.count >= HealthRules.enoughDays else { return false }
        if m.lasting, m.lowIsWorse ? p.warn < s.warn || p.bad < s.bad : p.warn > s.warn || p.bad > s.bad { return false }
        if v.filter({ m.past($0, p.warn) }).count * 2 > v.count { return false }
        return m.lowIsWorse || p.warn <= max(s.warn, v.max()! * 2)
    }
    private static func changed(_ p: [Pick], _ t: HealthThresholds) -> [Pick] {
        p.filter { t[$0.measure].warn != $0.warn || t[$0.measure].bad != $0.bad }
    }

    /// With no AI: what follows how the Mac is worked. Attention a tenth above what 95% of the days stayed under, serious
    /// 1.7 times that. Not under half the standard limit, so a quiet Mac is not nagged about next to nothing.
    static func here(_ days: Days, _ t: HealthThresholds) -> [Pick] {
        let standard = HealthThresholds()
        return changed([HealthMeasure.ssdWrite, .swap, .swapOut, .app, .growth].compactMap { m in
            guard let v = days[m]?.map(\.value), v.count >= HealthRules.enoughDays else { return nil }
            func up(_ x: Double) -> Double { m.rounded((x / m.step - 1e-9).rounded(.up) * m.step) }
            let w = max(up(at(0.95, v) * 1.1), up(standard[m].warn / 2), m.range.lowerBound)
            let p = Pick(measure: m, warn: w, bad: min(max(up(w * 1.7), w + m.step), m.range.upperBound))
            return HealthLimit(warn: p.warn, bad: p.bad).fits(m) ? p : nil
        }, t)
    }
}
