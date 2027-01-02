import Foundation

// Tests for the usage log (Clip/UsageLog.swift) and the Translate offer (Clip/TranslateOffer.swift).
// The log is written to a temporary folder; nothing touches the real Application Support.

var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("usage-test-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: dir) }

// MARK: Writing and reading

var clock = Date(timeIntervalSince1970: 1_765_500_000)   // 2025-12-12
let log = UsageLog(directory: dir, now: { clock })
log.log("selection", ["app": "com.google.Chrome", "len": "11-50", "decoded": true, "kind": "JWT", "translatable": false])
log.log("badge.shown", ["kind": "JWT", "translate": false, "ms": 140])
log.log("badge.outcome", ["outcome": "decode", "ms": 900])
log.log("bad", ["nested": ["no": 1], "ok": 1])   // a value that is not a scalar is dropped, the event stays
log.flush()
var all = log.events(since: .distantPast)
check(all.count == 4, "four events read back, got \(all.count)")
check(all.first?["e"] as? String == "selection" && all.first?["app"] as? String == "com.google.Chrome", "first event intact")
check(all.last?["nested"] == nil && all.last?["ok"] as? Int == 1, "non-scalar property dropped")
check(FileManager.default.fileExists(atPath: dir.appendingPathComponent(UsageLog.monthName(clock) + ".jsonl").path), "monthly file name")

// A later month goes to a new file; `since` filters by time.
clock = clock.addingTimeInterval(40 * 86_400)
log.log("popover.open", ["via": "icon"])
log.flush()
let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
check(files.filter { $0.hasSuffix(".jsonl") }.count == 2, "two monthly files, got \(files)")
check(log.events(since: clock.addingTimeInterval(-60)).count == 1, "since filters older events")

// CSV: header, one row per event, quoting.
log.log("vault.use", ["source": "page, bezel"])
let csv = log.csv()
let csvLines = csv.split(separator: "\n")
check(csvLines.first?.hasPrefix("time,event,") == true, "csv header")
check(csvLines.count == 7, "csv has header + 6 rows, got \(csvLines.count)")
check(csv.contains("\"page, bezel\""), "csv quotes a comma")

check(log.firstEventTime() == 1_765_500_000_000, "oldest event time from the oldest file")
log.clear()
check(log.firstEventTime() == nil, "no oldest time once cleared")
check(log.events(since: .distantPast).isEmpty, "clear removes everything")

// MARK: Summary

let t0 = 1_765_500_000_000
func ev(_ e: String, _ dayOffset: Int = 0, _ p: [String: Any] = [:]) -> [String: Any] {
    p.merging(["e": e, "t": t0 + dayOffset * 86_400_000]) { a, _ in a }
}
let events: [[String: Any]] = [
    ev("selection", 0, ["app": "a", "decoded": true, "kind": "JWT", "len": "11-50"]),
    ev("selection", 0, ["app": "a", "decoded": false, "len": "1-10"]),
    ev("selection", -1, ["app": "b", "decoded": true, "kind": "Hash", "translatable": true, "len": "51-200"]),
    ev("badge.shown", 0, ["ms": 100, "translate": true]),
    ev("badge.shown", 0, ["ms": 300]),
    ev("badge.outcome", 0, ["outcome": "translate", "ms": 800]),
    ev("badge.outcome", 0, ["outcome": "timeout", "ms": 6000]),
    ev("popover.open", 0, ["via": "icon"]),
    ev("popover.close", 0, ["ms": 1_000, "reason": "outside", "tabs": "ts json"]),
    ev("popover.close", 0, ["ms": 20_000, "reason": "pick", "tabs": "clip"]),
    ev("hotkey.translate", 0, ["press": "single"]),
    ev("hotkey.translate", 0, ["press": "double", "result": "translate", "grabMs": 90]),
    ev("translate.engine", 0, ["engine": "apple", "ok": true, "ms": 200]),
    ev("translate.engine", 0, ["engine": "apple", "ok": false, "ms": 50]),
    ev("vault.use", 0, ["source": "bezel", "paste": true, "unlock": true, "ms": 1500]),
]
let end = Date(timeIntervalSince1970: Double(t0) / 1000)
let s = UsageSummary.make(events, days: 7, end: end)
let sel = s["selection"] as? [String: Any] ?? [:]
check(sel["total"] as? Int == 3 && sel["decodable"] as? Int == 2 && sel["translatable"] as? Int == 1, "selection counts")
check((sel["apps"] as? [[String: Any]])?.first?["key"] as? String == "a", "top app first")
let badge = s["badge"] as? [String: Any] ?? [:]
check(badge["shown"] as? Int == 2 && badge["withTranslate"] as? Int == 1, "badge shown counts")
check(badge["clickRate"] as? Double == 0.5, "badge click rate 1 of 2")
check(badge["latencyP50"] as? Int == 100, "badge latency median (nearest rank)")
let pop = s["popover"] as? [String: Any] ?? [:]
check(pop["opens"] as? Int == 1 && pop["dwellP50"] as? Int == 1_000 && pop["dwellP90"] as? Int == 20_000, "popover dwell")
let hist = (pop["dwellHist"] as? [[String: Any]] ?? []).map { $0["n"] as? Int ?? -1 }
check(hist == [1, 0, 0, 1, 0, 0], "dwell histogram, got \(hist)")
check(((pop["tabs"] as? [[String: Any]]) ?? []).count == 3, "tabs split on spaces")
let hk = s["hotkey"] as? [String: Any] ?? [:]
check(hk["translateSingle"] as? Int == 1 && hk["translateDouble"] as? Int == 1 && hk["grabP50"] as? Int == 90, "hotkey counts")
let engines = s["engines"] as? [[String: Any]] ?? []
check(engines.count == 1 && engines[0]["errors"] as? Int == 1 && engines[0]["p50"] as? Int == 200, "engine latency counts only successes")
let daily = s["daily"] as? [[String: Any]] ?? []
check(daily.count == 7, "seven days")
check(daily.last?["selections"] as? Int == 2 && daily[5]["selections"] as? Int == 1, "daily selections by day")
check(daily.last?["badgeClicks"] as? Int == 1 && daily.last?["hotkeys"] as? Int == 2, "daily clicks and hotkeys")
check(UsageSummary.percentile([], 0.5) == nil && UsageSummary.percentile([5], 0.9) == 5, "percentile edges")
check(UsageText.lengthBucket("abc") == "1-10" && UsageText.lengthBucket(String(repeating: "x", count: 1_200)) == "1000+", "length buckets")

// MARK: Translate offer

check(TranslateOffer.translatable("The quick brown fox jumps over the lazy dog", target: "vi"), "English prose → offer for vi")
check(!TranslateOffer.translatable("The quick brown fox jumps over the lazy dog", target: "en"), "already the target language")
check(!TranslateOffer.translatable("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc", target: "vi"), "a JWT is not prose")
check(!TranslateOffer.translatable("1765500000", target: "vi"), "a number is not prose")
check(!TranslateOffer.translatable("TXYZ1234abcd", target: "vi"), "one token is not prose")
check(!TranslateOffer.translatable("/usr/local/bin/node_modules", target: "vi"), "a path is not prose")
check(TranslateOffer.text(source: "SGVsbG8gd29ybGQsIGhvdyBhcmUgeW91IHRvZGF5Pw==", decoded: "Hello world, how are you today?", target: "vi") == "Hello world, how are you today?", "decoded prose is what gets translated")
check(TranslateOffer.text(source: "1765500000", decoded: "2025-12-12 07:40", target: "vi") == nil, "a timestamp is not offered")

// MARK: The panel that opens by itself (Tools/PanelAlone.swift)

do {
    typealias Look = PanelAlone.Look
    /// Opened at 100 and looked at each second; `at`: what happens, by second. The second it closes, or nil.
    func run(via: String = "launch", reader: Bool = false, tab: String? = "home", _ at: [Int: (inout PanelAlone) -> Void] = [:], look: @escaping (Int) -> Look? = { _ in nil }) -> Int? {
        var p = PanelAlone()
        p.opened(via: via, reader: reader, at: 100)
        for s in 1...600 { at[s]?(&p); if p.look(look(s) ?? Look(tab: tab), at: 100 + Double(s)) { return s } }
        return nil
    }
    check(run() == 60, "nobody came: it closes after a minute")
    for via in ["icon", "hotkey", "menu", "reopen", "url", "notice", "buddy", "update", "vault", "other"] { check(run(via: via) == nil, "opened by \(via): never closed") }
    check(run([5: { $0.used() }]) == nil && run([59: { $0.used() }]) == nil, "a click or a key: it stays, for good")
    check(run(look: { $0 == 20 ? Look(pointer: true, tab: "home") : nil }) == nil, "the pointer was inside once")
    check(run(look: { $0 == 40 ? Look(busy: true, tab: "home") : nil }) == nil, "an update, a permission or a popup was under way")
    check(run([2: { $0.tabChanged(at: 102) }]) == 60, "the page finding its first tab is nobody")
    check(run([30: { $0.tabChanged(at: 130) }]) == nil, "another tab is somebody")
    check(run(tab: "start") == nil, "the guide of the first days stays")
    check(run(tab: nil) == nil && run(look: { $0 < 70 ? Look() : nil }) == 70, "not before it is known what shows")
    check(run(reader: true) == nil, "with VoiceOver it stays")
    var p = PanelAlone(); p.opened(via: "launch", reader: false, at: 0); p.used(); p.opened(via: "icon", reader: false, at: 5)
    check(!p.look(Look(tab: "home"), at: 500), "the next opening has nothing of it")
}

print(failures == 0 ? "OK — \(checks) usage checks passed" : "\(failures)/\(checks) usage checks FAILED")
exit(failures == 0 ? 0 : 1)
