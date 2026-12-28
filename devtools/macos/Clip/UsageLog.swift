import Foundation

/// Local log of how the user interacts with the app, for UI/UX work (Settings › Usage).
///
/// Metadata only. Never put selected text, clip text, a translation or a Vault name in an event:
/// the file is plain JSON lines on disk. Allowed: event names, decoded kinds, length buckets,
/// durations, counts, and the bundle id of the app the user was in.
///
/// One file per month: `<dir>/2026-12.jsonl`, one event per line `{"t":<unix ms>,"e":"…",…}`.
/// Kept until the user deletes it (Settings › Usage › Delete all).
final class UsageLog: @unchecked Sendable {
    static let shared = UsageLog(directory: SupportFolder.url.appendingPathComponent("usage", isDirectory: true))

    let directory: URL
    private let queue = DispatchQueue(label: "devtools.usage", qos: .utility)
    private var buffer: [String] = []
    private var flushScheduled = false
    private let now: () -> Date

    init(directory: URL, now: @escaping () -> Date = Date.init) {
        self.directory = directory
        self.now = now
    }

    /// Records one event. Cheap on the caller: encoding and disk work happen on a background queue.
    /// Values must be String, Int, Double or Bool.
    func log(_ event: String, _ props: [String: Any] = [:]) {
        let at = now()
        queue.async { [self] in
            var record = props.filter { Self.allowed($0.value) }
            record["t"] = Int((at.timeIntervalSince1970 * 1000).rounded())
            record["e"] = event
            guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
                  let line = String(data: data, encoding: .utf8) else { return }
            buffer.append(line)
            if buffer.count >= 50 { writeBuffer() } else if !flushScheduled {
                flushScheduled = true
                queue.asyncAfter(deadline: .now() + 5) { [self] in writeBuffer() }
            }
        }
    }

    /// Writes what is buffered now (app quitting, or before reading).
    func flush() { queue.sync { writeBuffer() } }

    /// Every event from `since` on, oldest first. Unreadable lines are skipped.
    func events(since: Date) -> [[String: Any]] {
        flush()
        let sinceMs = Int(since.timeIntervalSince1970 * 1000)
        let firstMonth = Self.monthName(since)
        let files = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jsonl" && $0.deletingPathExtension().lastPathComponent >= firstMonth }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var out: [[String: Any]] = []
        for file in files {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                guard let data = line.data(using: .utf8),
                      let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                      let t = obj["t"] as? Int, t >= sinceMs else { continue }
                out.append(obj)
            }
        }
        return out
    }

    /// Unix ms of the oldest stored event, or nil when there is none. Reads only the oldest file's first line.
    func firstEventTime() -> Int? {
        flush()
        let oldest = ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "jsonl" }.min { $0.lastPathComponent < $1.lastPathComponent }
        guard let oldest, let text = try? String(contentsOf: oldest, encoding: .utf8),
              let line = text.split(separator: "\n").first, let data = line.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return obj["t"] as? Int
    }

    /// Deletes every stored event and anything still buffered.
    func clear() {
        queue.sync {
            buffer = []
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// The whole log as CSV: time (ISO 8601), event, then one column per property seen.
    func csv() -> String {
        let all = events(since: .distantPast)
        let keys = Array(Set(all.flatMap(\.keys)).subtracting(["t", "e"])).sorted()
        let iso = ISO8601DateFormatter()
        var lines = [(["time", "event"] + keys).joined(separator: ",")]
        for row in all {
            let t = Date(timeIntervalSince1970: Double(row["t"] as? Int ?? 0) / 1000)
            let cells = [iso.string(from: t), row["e"] as? String ?? ""] + keys.map { key in
                switch row[key] {
                case let b as Bool: return b ? "true" : "false"
                case let v?: return "\(v)"
                case nil: return ""
                }
            }
            lines.append(cells.map(Self.csvCell).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Private

    private func writeBuffer() {
        flushScheduled = false
        guard !buffer.isEmpty else { return }
        let text = buffer.joined(separator: "\n") + "\n"
        buffer = []
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(Self.monthName(now()) + ".jsonl")
        guard let data = text.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: file)
        }
    }

    private static func allowed(_ value: Any) -> Bool {
        value is String || value is Int || value is Double || value is Bool
    }

    static func monthName(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
        return String(format: "%04d-%02d", c.year ?? 1970, c.month ?? 1)
    }

    private static func csvCell(_ s: String) -> String {
        s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}

/// Durations from a monotonic clock, so changing the Mac's time never makes a negative or huge duration.
enum UsageClock {
    static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func ms(since start: UInt64) -> Int { Int((now() &- start) / 1_000_000) }
}

/// What may be recorded about a piece of text: its rough size, never its content.
enum UsageText {
    static func lengthBucket(_ text: String) -> String {
        switch text.count {
        case ..<11: return "1-10"
        case ..<51: return "11-50"
        case ..<201: return "51-200"
        case ..<1001: return "201-1000"
        default: return "1000+"
        }
    }
}

/// Turns raw events into the numbers the Settings dashboard draws. Pure: tested without disk.
enum UsageSummary {
    /// Popover dwell buckets, in seconds (upper bounds; the last is open-ended).
    static let dwellBuckets: [(label: String, upTo: Int)] = [
        ("<2s", 2_000), ("2–5s", 5_000), ("5–15s", 15_000), ("15–60s", 60_000), ("1–5m", 300_000), (">5m", Int.max),
    ]

    static func make(_ events: [[String: Any]], days: Int, end: Date, calendar: Calendar = .current) -> [String: Any] {
        func str(_ e: [String: Any], _ k: String) -> String { e[k] as? String ?? "" }
        func int(_ e: [String: Any], _ k: String) -> Int? { e[k] as? Int ?? (e[k] as? Double).map { Int($0) } }
        func bool(_ e: [String: Any], _ k: String) -> Bool { e[k] as? Bool ?? false }
        func count(_ values: [String]) -> [[String: Any]] {
            Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +)
                .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                .map { ["key": $0.key, "n": $0.value] }
        }
        let by = Dictionary(grouping: events) { str($0, "e") }
        let ev: (String) -> [[String: Any]] = { by[$0] ?? [] }

        // Selection → badge → outcome
        let selections = ev("selection")
        let shown = ev("badge.shown")
        let outcomes = ev("badge.outcome")
        let outcomeCount = Dictionary(outcomes.map { (str($0, "outcome"), 1) }, uniquingKeysWith: +)

        // Popover
        let closes = ev("popover.close")
        let dwell = closes.compactMap { int($0, "ms") }.sorted()
        var dwellHist = dwellBuckets.map { ["label": $0.label, "n": 0] as [String: Any] }
        for ms in dwell {
            if let i = dwellBuckets.firstIndex(where: { ms < $0.upTo }) { dwellHist[i]["n"] = (dwellHist[i]["n"] as? Int ?? 0) + 1 }
        }

        // ⌃⇧T: single presses that never became a double
        let hotkeys = ev("hotkey.translate")
        let singles = hotkeys.filter { str($0, "press") == "single" }.count
        let doubles = hotkeys.filter { str($0, "press") == "double" }

        // Engines
        let engineRows = Dictionary(grouping: ev("translate.engine")) { str($0, "engine") }
            .sorted { $0.key < $1.key }
            .map { name, rows -> [String: Any] in
                let ms = rows.filter { bool($0, "ok") }.compactMap { int($0, "ms") }.sorted()
                return ["engine": name, "n": rows.count, "errors": rows.filter { !bool($0, "ok") }.count,
                        "p50": percentile(ms, 0.5) ?? 0, "p90": percentile(ms, 0.9) ?? 0]
            }

        // The button after ⌘C (Clip/CopyOffer.swift): shown, used, closed by hand, per kind and per app.
        let copies = ev("copy.shown"), ends = ev("copy.outcome")
        func copyRows(_ field: String) -> [[String: Any]] {
            count(copies.map { str($0, field) }).map { row in
                let key = row["key"] as? String ?? "", mine = ends.filter { str($0, field) == key }
                return ["key": key, "shown": row["n"] ?? 0, "used": mine.filter { str($0, "outcome") == "used" }.count,
                        "closed": mine.filter { str($0, "outcome") == "closed" }.count]
            }
        }

        // Daily series, oldest first, `days` long, ending on `end`'s day.
        let today = calendar.startOfDay(for: end)
        let dayKeys: [Date] = (0..<max(days, 1)).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let fmt = DateFormatter(); fmt.calendar = calendar; fmt.dateFormat = "yyyy-MM-dd"
        var series: [String: [String: Int]] = [:]
        for e in events {
            guard let t = int(e, "t") else { continue }
            let key = fmt.string(from: Date(timeIntervalSince1970: Double(t) / 1000))
            let field: String
            switch str(e, "e") {
            case "selection": field = "selections"
            case "badge.outcome" where ["decode", "translate"].contains(str(e, "outcome")): field = "badgeClicks"
            case "popover.open": field = "popovers"
            case "vault.use": field = "vault"
            case "hotkey.translate", "hotkey.clip", "hotkey.speak", "hotkey.send", "hotkey.palette", "hotkey.terminal": field = "hotkeys"
            default: continue
            }
            series[key, default: [:]][field, default: 0] += 1
        }
        let daily = dayKeys.map { d -> [String: Any] in
            let key = fmt.string(from: d)
            var row: [String: Any] = ["day": key]
            for f in ["selections", "badgeClicks", "popovers", "vault", "hotkeys"] { row[f] = series[key]?[f] ?? 0 }
            return row
        }

        let clicks = (outcomeCount["decode"] ?? 0) + (outcomeCount["translate"] ?? 0)
        return [
            "days": days,
            "events": events.count,
            "selection": [
                "total": selections.count,
                "decodable": selections.filter { bool($0, "decoded") }.count,
                "translatable": selections.filter { bool($0, "translatable") }.count,
                "kinds": count(selections.filter { bool($0, "decoded") }.map { str($0, "kind") }),
                "apps": Array(count(selections.map { str($0, "app") }.filter { !$0.isEmpty }).prefix(8)),
                "lengths": count(selections.map { str($0, "len") }),
            ],
            "badge": [
                "shown": shown.count,
                "withTranslate": shown.filter { bool($0, "translate") }.count,
                "latencyP50": percentile(shown.compactMap { int($0, "ms") }.sorted(), 0.5) ?? 0,
                "decode": outcomeCount["decode"] ?? 0,
                "translate": outcomeCount["translate"] ?? 0,
                "timeout": outcomeCount["timeout"] ?? 0,
                "dismissed": outcomeCount["dismissed"] ?? 0,
                "clickRate": shown.isEmpty ? 0 : Double(clicks) / Double(shown.count),
                "dwellP50": percentile(outcomes.compactMap { int($0, "ms") }.sorted(), 0.5) ?? 0,
            ],
            "copy": [
                "shown": copies.count,
                "used": ends.filter { str($0, "outcome") == "used" }.count,
                "closed": ends.filter { str($0, "outcome") == "closed" }.count,
                "quiet": ev("copy.quiet").count,
                "real": ev("copy.real").count,
                "kinds": copyRows("kind"),
                "apps": Array(copyRows("app").filter { $0["key"] as? String != "" }.prefix(8)),
            ],
            "popover": [
                "opens": ev("popover.open").count,
                "via": count(ev("popover.open").map { str($0, "via") }),
                "dwellP50": percentile(dwell, 0.5) ?? 0,
                "dwellP90": percentile(dwell, 0.9) ?? 0,
                "dwellHist": dwellHist,
                "reasons": count(closes.map { str($0, "reason") }),
                "tabs": Array(count(closes.flatMap { str($0, "tabs").split(separator: " ").map(String.init) }).prefix(10)),
            ],
            "hotkey": [
                "translateDouble": doubles.count,
                "translateSingle": singles,
                "results": count(doubles.map { str($0, "result") }),
                "grabP50": percentile(doubles.compactMap { int($0, "grabMs") }.sorted(), 0.5) ?? 0,
                "clip": ev("hotkey.clip").count,
                "open": ev("popover.open").filter { str($0, "via") == "hotkey" }.count,
                "speak": ev("hotkey.speak").count,
                "send": ev("hotkey.send").count,
                "palette": ev("hotkey.palette").count,
                "terminal": ev("hotkey.terminal").count,
                "clipOutcomes": count(ev("hotkey.clip").map { str($0, "outcome") }),
                "clipP50": percentile(ev("hotkey.clip").compactMap { int($0, "ms") }.sorted(), 0.5) ?? 0,
            ],
            "engines": engineRows,
            "vault": [
                "uses": ev("vault.use").count,
                "sources": count(ev("vault.use").map { str($0, "source") }),
                "pasted": ev("vault.use").filter { bool($0, "paste") }.count,
                "unlocked": ev("vault.use").filter { bool($0, "unlock") }.count,
                "p50": percentile(ev("vault.use").compactMap { int($0, "ms") }.sorted(), 0.5) ?? 0,
            ],
            "daily": daily,
        ]
    }

    /// Nearest-rank percentile of an ascending array.
    static func percentile(_ sorted: [Int], _ p: Double) -> Int? {
        guard !sorted.isEmpty else { return nil }
        let rank = Int((p * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank - 1, 0), sorted.count - 1)]
    }
}
