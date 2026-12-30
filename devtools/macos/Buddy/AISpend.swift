import Foundation

// What Dev Buddy's own AI answers used: tokens and money, counted from the day this version was installed.
// Only counts are kept, never a word of a question or an answer. Claude Code and the Claude plan are not in here:
// they are someone else's use, shown on their own page. Pure except `AISpend`, which keeps one small file.

/// The tokens of one attempt at an answer. `input` leaves out what came from or went to the cache.
struct AIUse: Equatable, Sendable {
    var model = "", input = 0, output = 0, cacheRead = 0, cacheWrite = 0, cacheWriteHour = 0
    /// US dollars, when the company says so itself.
    var cost: Double?
    var tokens: Int { input + output + cacheRead + cacheWrite + cacheWriteHour }
}

/// Picks the token counts out of an answer, whichever of the two formats it comes in.
struct AIMeter {
    /// One per attempt: a declined Claude answer is written again by another model, and each is billed at its own price.
    private(set) var uses: [AIUse] = []
    /// The counts are final: nothing more is worth waiting for.
    private(set) var done = false

    /// One line of a stream, `data: {…}` or bare JSON. Lines without counts cost a text search, nothing more.
    mutating func take(_ line: String) {
        if line.hasPrefix("data:"), line.hasSuffix("[DONE]") { done = true; return }
        guard line.contains("\"usage\""), !line.contains("\"usage\":null") || line.contains("x_groq") else { return }
        take(Data((line.hasPrefix("data:") ? line.dropFirst(5) : line[...]).utf8))
    }
    /// A whole answer, or one event.
    mutating func take(_ body: Data) {
        guard let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] else { return }
        if j["done"] as? Bool == true, let out = Self.int(j, "eval_count") {   // Ollama's own form
            uses = [AIUse(model: j["model"] as? String ?? "", input: Self.int(j, "prompt_eval_count") ?? 0, output: out)]; done = true
            return
        }
        let message = j["message"] as? [String: Any], groq = j["x_groq"] as? [String: Any]
        guard let u = j["usage"] as? [String: Any] ?? message?["usage"] as? [String: Any] ?? groq?["usage"] as? [String: Any] else { return }
        let model = (j["model"] ?? message?["model"]) as? String
        if u["prompt_tokens"] != nil || u["completion_tokens"] != nil {
            let all = Self.int(u, "prompt_tokens") ?? 0, cached = Self.int(u["prompt_tokens_details"] as? [String: Any], "cached_tokens") ?? 0
            uses = [AIUse(model: model ?? "", input: max(0, all - cached), output: Self.int(u, "completion_tokens") ?? 0, cacheRead: min(all, cached), cost: (u["cost"] as? NSNumber)?.doubleValue)]
            done = true
            return
        }
        guard u["input_tokens"] != nil || u["output_tokens"] != nil else { return }
        // The first event of a stream has the input and hardly any output; the last one the totals.
        let start = j["type"] as? String == "message_start"
        if let tries = u["iterations"] as? [[String: Any]], tries.count > 1 {
            uses = tries.map { Self.claude($0, onto: AIUse(model: $0["model"] as? String ?? model ?? "")) }
        } else {
            uses = [Self.claude(u, onto: uses.count == 1 && !start ? uses[0] : AIUse())]
            if let model { uses[0].model = model }
        }
        done = !start
    }
    static func of(_ body: Data) -> AIMeter { var m = AIMeter(); m.take(body); return m }

    /// Counts in a later event replace earlier ones; those it leaves out stay.
    private static func claude(_ u: [String: Any], onto was: AIUse) -> AIUse {
        var r = was
        r.output = int(u, "output_tokens") ?? r.output
        r.cacheRead = int(u, "cache_read_input_tokens") ?? r.cacheRead
        if let n = int(u, "input_tokens") { r.input = n }
        if let n = int(u, "cached_input_tokens") { r.cacheRead = n; r.input = max(0, r.input - n) }   // Codex counts them inside the input
        if let all = int(u, "cache_creation_input_tokens") {
            let hour = int(u["cache_creation"] as? [String: Any], "ephemeral_1h_input_tokens") ?? 0
            r.cacheWriteHour = min(all, hour); r.cacheWrite = max(0, all - hour)
        }
        return r
    }
    private static func int(_ d: [String: Any]?, _ k: String) -> Int? { (d?[k] as? NSNumber).map { max(0, $0.intValue) } }
}

/// Claude's prices, US dollars for a million tokens. The API gives tokens and no amount, so what comes of this is an estimate.
enum AIPrices {
    /// The day the table was read from platform.claude.com. Shown next to every estimate.
    static let asOf = "2026-12-24"
    struct Price { var input: Double, output: Double, read: Double }

    static func of(_ u: AIUse) -> Price? {
        // One price per tier: Fable 5.2, Opus and Sonnet 5.5 and 5.6, Haiku 5.5. Another version of a tier borrows its price.
        // When a version comes with a new price, give it its own line above its tier.
        guard u.model.hasPrefix("claude-") else { return nil }
        func tier(_ s: String) -> Bool { u.model.contains("-" + s) }
        if tier("fable") { return Price(input: 8, output: 40, read: 0.2) }
        if tier("opus") { return Price(input: 4, output: 20, read: 0.2) }
        if tier("sonnet") { return Price(input: 2, output: 10, read: 0.1) }
        if tier("haiku") {
            let long = u.tokens - u.output > 100_000
            return long ? Price(input: 0.5, output: 2.5, read: 0.05) : Price(input: 0.1, output: 0.5, read: 0.01)
        }
        return nil
    }
    /// Writing to the cache costs a quarter more than reading plain input, twice as much when it is kept for an hour.
    static func dollars(_ u: AIUse) -> Double? {
        guard let p = of(u) else { return nil }
        let input = Double(u.input) + Double(u.cacheWrite) * 1.25 + Double(u.cacheWriteHour) * 2
        return (input * p.input + Double(u.output) * p.output + Double(u.cacheRead) * p.read) / 1_000_000
    }
}

/// One source's answers, added up over a day or longer.
struct AIRow: Codable, Equatable, Sendable {
    /// How its money is known.
    enum Kind: String, Sendable { case plan, free, money, unknown }

    var answers = 0, input = 0, output = 0
    /// Dollars: said by the company, and worked out from `AIPrices`.
    var paid = 0.0, estimate = 0.0
    /// Answers whose price nobody knows, and answers that came with no token counts at all.
    var unpriced = 0, uncounted = 0
    var tokens: Int { input + output }

    static func + (a: AIRow, b: AIRow) -> AIRow {
        AIRow(answers: a.answers + b.answers, input: a.input + b.input, output: a.output + b.output, paid: a.paid + b.paid,
              estimate: a.estimate + b.estimate, unpriced: a.unpriced + b.unpriced, uncounted: a.uncounted + b.uncounted)
    }
    /// One answer from `source`.
    static func of(_ uses: [AIUse], source: String) -> AIRow {
        var r = AIRow(answers: 1)
        let priced = kind(source) == nil
        guard !uses.isEmpty else { r.uncounted = 1; if priced { r.unpriced = 1 }; return r }
        var missing = false
        for u in uses {
            r.input += u.tokens - u.output; r.output += u.output
            guard priced else { continue }
            if let c = u.cost { r.paid += c } else if source == "claude", let d = AIPrices.dollars(u) { r.estimate += d } else { missing = true }
        }
        if missing { r.unpriced = 1 }
        return r
    }
    /// Sources that never bill an answer. nil: it depends on the answer.
    static func kind(_ source: String) -> Kind? {
        if source.hasPrefix("cli.") { return .plan }
        return source == "local" || source == "omlx" || source == "other.here" ? .free : nil
    }
    func kind(_ source: String) -> Kind {
        if let k = Self.kind(source) { return k }
        if paid + estimate > 0 { return .money }
        return unpriced > 0 ? .unknown : .free
    }
}

/// Every day's answers by source, and the day counting began.
struct AIBook: Codable, Equatable, Sendable {
    var since: String
    var days: [String: [String: AIRow]] = [:]
    static let keep = 400

    static func day(_ d: Date, _ calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    mutating func add(_ row: AIRow, source: String, day: String) {
        days[day, default: [:]][source] = (days[day]?[source] ?? AIRow()) + row
        for old in days.keys.sorted().dropLast(Self.keep) { days[old] = nil }
    }

    /// The AI port hands questions on: the source behind it is the one that counts, when the answer gives it away.
    static func source(_ id: String, stays: Bool, uses: [AIUse]) -> String {
        if id == "other" { return stays ? "other.here" : "other" }
        guard id == "port" else { return id }
        if uses.contains(where: { $0.cost != nil }) { return "openrouter" }
        let model = uses.last?.model ?? ""
        return model.hasPrefix("claude-") ? "claude" : model.hasPrefix("local/") ? "local" : model.hasPrefix("omlx/") ? "omlx" : "port"
    }

    /// The calendar month `now` is in, by source (most money first, then most tokens), and the last days, oldest first.
    func page(_ now: Date, days shown: Int = 14, calendar: Calendar = .current) -> [String: Any] {
        let today = Self.day(now, calendar), month = String(today.prefix(7))
        var sources: [String: AIRow] = [:]
        for (d, rows) in days where d.hasPrefix(month) { for (s, r) in rows { sources[s] = (sources[s] ?? AIRow()) + r } }
        let sorted = sources.sorted { a, b in
            let x = a.value.paid + a.value.estimate, y = b.value.paid + b.value.estimate
            return x != y ? x > y : a.value.tokens != b.value.tokens ? a.value.tokens > b.value.tokens : a.key < b.key
        }
        let series = (0..<shown).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }.map { d -> [String: Any] in
            let key = Self.day(d, calendar), all = (days[key] ?? [:]).values.reduce(AIRow(), +)
            return ["day": key, "tokens": all.tokens, "money": all.paid + all.estimate, "answers": all.answers]
        }
        let total = sources.values.reduce(AIRow(), +)
        return ["since": since, "month": month, "prices": AIPrices.asOf, "days": series, "total": Self.json(total),
                "sources": sorted.map { s, r in Self.json(r).merging(["id": s, "kind": r.kind(s).rawValue]) { $1 } }]
    }
    private static func json(_ r: AIRow) -> [String: Any] {
        ["answers": r.answers, "input": r.input, "output": r.output, "tokens": r.tokens, "paid": r.paid, "estimate": r.estimate,
         "unpriced": r.unpriced, "uncounted": r.uncounted]
    }
}

/// The book on disk. Written a moment after an answer, on a queue of its own.
final class AISpend: @unchecked Sendable {
    static let shared = AISpend(file: SupportFolder.url.appendingPathComponent("ai-spend.json"))

    private let file: URL, queue = DispatchQueue(label: "devtools.aispend", qos: .utility), now: () -> Date
    private var book: AIBook?

    init(file: URL, now: @escaping () -> Date = Date.init) { self.file = file; self.now = now }

    /// Called as the app starts, so counting has a first day before the first answer.
    func begin() { queue.async { [self] in _ = load() } }

    func add(_ meter: AIMeter, id: String, stays: Bool = false) {
        let at = now()
        queue.async { [self] in
            var b = load()
            let source = AIBook.source(id, stays: stays, uses: meter.uses)
            b.add(.of(meter.uses, source: source), source: source, day: AIBook.day(at))
            book = b; save(b)
        }
    }
    func page() -> [String: Any] { queue.sync { load().page(now()) } }

    private func load() -> AIBook {
        if let book { return book }
        if let data = try? Data(contentsOf: file) {
            if let b = try? JSONDecoder().decode(AIBook.self, from: data) { book = b; return b }
            // Unreadable: put aside rather than written over.
            let aside = file.appendingPathExtension("unreadable")
            try? FileManager.default.removeItem(at: aside); try? FileManager.default.moveItem(at: file, to: aside)
        }
        let b = AIBook(since: AIBook.day(now()))
        book = b; save(b)
        return b
    }
    private func save(_ b: AIBook) {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        guard let data = try? e.encode(b) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
