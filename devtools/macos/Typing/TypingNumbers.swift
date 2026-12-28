import Foundation

/// What Typing writes into the usage log (Clip/UsageLog.swift): `lang.auto` {app, to}, `lang.manual` {app, to, corrected, early},
/// `paste.secret` {place, masked, kinds}. App ids, source ids, kinds and yes/no. Never a text, a window title or an address.
enum TypingNumbers {
    /// "Chrome: you always change to Vietnamese. Keep it?"
    struct Suggestion: Equatable {
        var app: String
        var source: String
        var times: Int
    }

    struct Total: Equatable {
        var auto = 0, corrected = 0, masked = 0
        var suggestion: Suggestion?
    }

    /// At least this often, and this large a part of the changes made on arriving in the app.
    static let often = 3, share = 0.75

    static func make(_ events: [[String: Any]], memory: LanguageMemory, sources: [KeySource], passed: Set<String> = []) -> Total {
        var t = Total(), early: [String: [String: Int]] = [:]
        for e in events {
            switch e["e"] as? String {
            case "lang.auto": t.auto += 1
            case "lang.manual":
                if e["corrected"] as? Bool == true { t.corrected += 1 }
                if e["early"] as? Bool == true, let app = e["app"] as? String, let to = e["to"] as? String { early[app, default: [:]][to, default: 0] += 1 }
            case "paste.secret": if e["masked"] as? Bool == true { t.masked += 1 }
            default: break
            }
        }
        var best: Suggestion?
        for (app, to) in early.sorted(by: { $0.key < $1.key }) {
            guard let top = to.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), top.value >= often,
                  Double(top.value) >= share * Double(to.values.reduce(0, +)), sources.contains(where: { $0.id == top.key }) else { continue }
            if passed.contains(key(app, top.key)) || memory.rule(app) == .leave || memory.rule(app) == .always(top.key) { continue }
            if top.value > best?.times ?? 0 { best = Suggestion(app: app, source: top.key, times: top.value) }
        }
        t.suggestion = best
        return t
    }

    /// A suggestion the person said no to stays away.
    static func key(_ app: String, _ source: String) -> String { app + " " + source }
}
