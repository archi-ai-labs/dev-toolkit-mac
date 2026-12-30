import Foundation

// What the AI answers used: reading the counts out of each company's answer, the prices, adding up, and the file.

var passed = 0, failed = 0
func check(_ ok: Bool, _ what: String, line: UInt = #line) {
    if ok { passed += 1 } else { failed += 1; print("  WRONG [line \(line)] \(what)") }
}
func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }
func read(_ lines: [String]) -> AIMeter { var m = AIMeter(); lines.forEach { m.take($0) }; return m }

// MARK: Claude

let start = #"data: {"type":"message_start","message":{"model":"claude-opus-5-5","usage":{"input_tokens":1000,"cache_creation_input_tokens":300,"cache_read_input_tokens":2000,"cache_creation":{"ephemeral_5m_input_tokens":200,"ephemeral_1h_input_tokens":100},"output_tokens":1}}}"#
let end = #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":500}}"#
var m = read([start])
check(!m.done && m.uses.count == 1 && m.uses[0].output == 1, "a stream that has only begun is not final")
m.take(end)
check(m.done && m.uses == [AIUse(model: "claude-opus-5-5", input: 1000, output: 500, cacheRead: 2000, cacheWrite: 200, cacheWriteHour: 100)], "the last event adds the output and keeps the rest")
// 1000 + 200 × 1.25 + 100 × 2 = 1450 input at $4, 500 output at $20, 2000 read at $0.20
check(near(AIPrices.dollars(m.uses[0])!, (1450 * 4 + 500 * 20 + 2000 * 0.2) / 1e6), "Opus with the cache")
check(read([#"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"\"usage\": 5"}}"#]).uses.isEmpty, "the word usage in an answer is not a count")
check(near(AIPrices.dollars(AIUse(model: "claude-haiku-5-5", input: 100_000, output: 1000))!, 0.0105), "Haiku, short prompt")
check(near(AIPrices.dollars(AIUse(model: "claude-haiku-5-5", input: 60_000, output: 1000, cacheRead: 40_001))!, (60_000 * 0.5 + 1000 * 2.5 + 40_001 * 0.05) / 1e6), "Haiku, a prompt over 100k counts the cache")
check(["claude-sonnet-5-5-20261101", "claude-sonnet-5-9", "claude-sonnet-7"].allSatisfy { AIPrices.of(AIUse(model: $0))?.input == 2 }
      && AIPrices.of(AIUse(model: "claude-opus-6"))?.output == 20, "a version that is not in the table borrows its tier's price")
check(["gpt-9", "claude-new-9", "my-opus-5", ""].allSatisfy { AIPrices.of(AIUse(model: $0)) == nil }, "another company or an unknown tier has no price")

do {
    let m = AIMeter.of(Data(#"{"model":"small:4b","message":{"content":"x"},"done":true,"prompt_eval_count":300,"eval_count":20}"#.utf8))
    check(m.done && m.uses == [AIUse(model: "small:4b", input: 300, output: 20)], "Ollama's own form")
}
let two = AIMeter.of(Data(#"{"model":"claude-opus-5-6","content":[],"usage":{"input_tokens":400,"output_tokens":200,"iterations":[{"type":"message","model":"claude-fable-5-2","input_tokens":500,"output_tokens":100},{"type":"fallback_message","model":"claude-opus-5-6","input_tokens":400,"output_tokens":200}]}}"#.utf8))
let twoRow = AIRow.of(two.uses, source: "claude")
check(two.uses.count == 2 && twoRow.tokens == 1200 && near(twoRow.estimate, (500 * 8 + 100 * 40 + 400 * 4 + 200 * 20) / 1e6) && twoRow.answers == 1, "a second try is billed at its own model's price")

// MARK: OpenAI format

let words = #"data: {"model":"x/y","choices":[{"delta":{"content":"Hi"},"finish_reason":null}],"usage":null}"#
let router = read([words, #"data: {"model":"x/y","choices":[{"delta":{},"finish_reason":"stop"}],"usage":{"prompt_tokens":120,"completion_tokens":30,"cost":0.0021,"prompt_tokens_details":{"cached_tokens":20}}}"#])
check(router.done && router.uses == [AIUse(model: "x/y", input: 100, output: 30, cacheRead: 20, cost: 0.0021)], "OpenRouter says the cost itself")
check(!read([words]).done && read([words, "data: [DONE]"]).done && read(["data: [DONE]"]).uses.isEmpty, "done without counts")
check(read([#"data: {"model":"g","choices":[],"usage":null,"x_groq":{"usage":{"prompt_tokens":5,"completion_tokens":6}}}"#]).uses == [AIUse(model: "g", input: 5, output: 6)], "Groq's own place for the counts")

// MARK: Tools on this Mac

let cli = read([#"{"type":"stream_event","event":{"type":"message_start","message":{"model":"claude-opus-5-5","usage":{"input_tokens":3,"output_tokens":1}}}}"#,
                #"{"type":"assistant","message":{"model":"claude-opus-5-5","usage":{"input_tokens":3,"output_tokens":2}}}"#,
                #"{"type":"result","is_error":false,"total_cost_usd":0.02,"usage":{"input_tokens":3,"cache_read_input_tokens":900,"output_tokens":40}}"#])
check(cli.uses.count == 1 && cli.uses[0].tokens == 943 && cli.uses[0].cost == nil, "Claude Code: the result line has the totals, its cost is not a bill")
check(AIRow.of(cli.uses, source: "cli.claude").kind("cli.claude") == .plan && AIRow.of(cli.uses, source: "cli.claude").estimate == 0, "a plan has no price per answer")
check(read([#"{"type":"turn.completed","usage":{"input_tokens":100,"cached_input_tokens":60,"output_tokens":9}}"#]).uses == [AIUse(input: 40, output: 9, cacheRead: 60)], "Codex counts the cache inside the input")

// MARK: Rows and sources

check(AIRow.of([], source: "groq") == AIRow(answers: 1, unpriced: 1, uncounted: 1) && AIRow.of([], source: "local") == AIRow(answers: 1, uncounted: 1), "an answer without counts is said, not made up")
check(AIRow.of([AIUse(model: "g", input: 5, output: 6)], source: "groq").kind("groq") == .unknown, "tokens but no price")
check(AIRow.of([AIUse(input: 5, cost: 0)], source: "openrouter").kind("openrouter") == .free, "a free model")
check(AIRow.of([AIUse(model: "claude-new-9", input: 5)], source: "claude").kind("claude") == .unknown, "a Claude model that is not in the table")
check(AIBook.source("other", stays: true, uses: []) == "other.here" && AIBook.source("other", stays: false, uses: []) == "other", "a server on this Mac, or elsewhere")
check(AIBook.source("port", stays: false, uses: [AIUse(cost: 0.1)]) == "openrouter" && AIBook.source("port", stays: false, uses: [AIUse(model: "claude-haiku-5-5")]) == "claude"
      && AIBook.source("port", stays: false, uses: [AIUse(model: "local/a")]) == "local" && AIBook.source("port", stays: false, uses: [AIUse(model: "omlx/a")]) == "omlx" && AIRow.kind("omlx") == .free && AIBook.source("port", stays: false, uses: [AIUse(model: "openai/gpt-oss-20b")]) == "port", "what is behind the AI port")

// MARK: Adding up

var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 1))!
var book = AIBook(since: "2026-11-20")
func row(_ t: Int, est: Double = 0, paid: Double = 0) -> AIRow { AIRow(answers: 1, input: t, output: 0, paid: paid, estimate: est) }
book.add(row(10, est: 5), source: "claude", day: "2026-11-30")
book.add(row(100, est: 1), source: "claude", day: "2026-12-01")
book.add(row(200, est: 2), source: "claude", day: "2026-12-03")
book.add(row(50, paid: 4), source: "openrouter", day: "2026-12-03")
book.add(row(9000), source: "local", day: "2026-12-03")
let page = book.page(now, calendar: cal)
let total = page["total"] as! [String: Any], sources = page["sources"] as! [[String: Any]], days = page["days"] as! [[String: Any]]
check(total["tokens"] as? Int == 9350 && near(total["estimate"] as! Double, 3) && near(total["paid"] as! Double, 4) && total["answers"] as? Int == 4, "this month only, November left out")
check(sources.map { $0["id"] as! String } == ["openrouter", "claude", "local"] && sources.map { $0["kind"] as! String } == ["money", "money", "free"], "most money first")
check(days.count == 14 && days.last?["day"] as? String == "2026-12-03" && days.last?["tokens"] as? Int == 9250 && days.first?["day"] as? String == "2026-11-20" && near(days[10]["money"] as! Double, 5), "14 days, last month's among them")
check(days.map { $0["tokens"] as! Int }.reduce(0, +) == 9360, "each day once")
for i in 0..<450 { book.add(row(1), source: "local", day: AIBook.day(cal.date(byAdding: .day, value: i, to: now)!, cal)) }
check(book.days.count == AIBook.keep, "old days go")

// MARK: The file

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("spend-\(UUID().uuidString)")
let file = dir.appendingPathComponent("ai-spend.json")
var spend = AISpend(file: file, now: { now })
spend.begin()
check(spend.page()["since"] as? String == AIBook.day(now), "counting begins with the first start")
DispatchQueue.concurrentPerform(iterations: 40) { _ in spend.add(router, id: "openrouter") }
_ = spend.page()
spend = AISpend(file: file, now: { now.addingTimeInterval(86400) })
let again = spend.page()
check((again["total"] as! [String: Any])["answers"] as? Int == 40 && (again["total"] as! [String: Any])["tokens"] as? Int == 6000 && again["since"] as? String == AIBook.day(now), "kept over a restart, first day too")
let text = try! String(contentsOf: file, encoding: .utf8)
check(!text.contains("Hi") && !text.contains("x/y"), "no words and no model names in the file")
try! Data("{broken".utf8).write(to: file)
check((AISpend(file: file, now: { now }).page()["total"] as! [String: Any])["answers"] as? Int == 0 && FileManager.default.fileExists(atPath: file.path + ".unreadable"), "an unreadable file is put aside")
try? FileManager.default.removeItem(at: dir)

// MARK: Processor and memory

typealias P = UseMeter.Proc
let mb: UInt64 = 1 << 20
var u = UseMeter()
u.take([P(pid: 1, part: "app", bytes: 70 * mb, cpu: 100, began: 0), P(pid: 5, part: "server", bytes: 50 * mb, cpu: 10, children: 4, began: 0)], at: 1000)
check(u.cpu == nil && u.points.isEmpty && u.bytes == 120 * mb, "one reading has memory, no processor yet")
// The server starts a child that began at 1001 and has used 0.3 s so far; a page helper began too.
u.take([P(pid: 1, part: "app", bytes: 70 * mb, cpu: 100.2, began: 0), P(pid: 5, part: "server", bytes: 50 * mb, cpu: 10.1, children: 4, began: 0),
        P(pid: 9, part: "server", bytes: 5 * mb, cpu: 0.3, began: 1001, child: true), P(pid: 7, part: "panel", bytes: 100 * mb, cpu: 0.5, began: 1000.5)], at: 1002)
check(near(u.parts["app"]!.cpu!, 10) && near(u.parts["server"]!.cpu!, 20) && near(u.parts["panel"]!.cpu!, 25) && near(u.cpu!, 55), "new processes count from their start")
// The child ended after 0.5 s in all: 0.3 was counted already.
u.take([P(pid: 1, part: "app", bytes: 70 * mb, cpu: 100.2, began: 0), P(pid: 5, part: "server", bytes: 50 * mb, cpu: 10.1, children: 4.5, began: 0), P(pid: 7, part: "panel", bytes: 100 * mb, cpu: 0.5, began: 1000.5)], at: 1004)
check(near(u.parts["server"]!.cpu!, 10) && near(u.cpu!, 10), "a child that ended is not counted twice")
u.take([P(pid: 1, part: "app", bytes: 70 * mb, cpu: 3, began: 1005), P(pid: 8, part: "widget", bytes: mb, cpu: 900, began: 20)], at: 1006)
check(near(u.parts["app"]!.cpu!, 150) && u.parts["widget"]!.cpu == 0 && u.parts["server"] == nil, "a number used again is another process; one only noticed now does not bring its past")
u.take([P(pid: 1, part: "app", bytes: 70 * mb, cpu: 4, began: 1005)], at: 1100)
check(u.cpu == nil && u.points.isEmpty, "after a gap it starts over")

func run(_ percent: Double, seconds: Int, bytes: UInt64 = 100 * mb) -> UseMeter {
    var m = UseMeter()
    for i in 0...(seconds / 3) { m.take([P(pid: 1, part: "app", bytes: bytes, cpu: Double(i) * 3 * percent / 100, began: 0)], at: Double(i * 3)) }
    return m
}
check(run(60, seconds: 90).high == ["cpu"] && run(60, seconds: 30).high.isEmpty && run(40, seconds: 90).high.isEmpty, "busy only after a minute of it")
check(run(5, seconds: 9, bytes: 801 * mb).high == ["memory"] && run(5, seconds: 9, bytes: 799 * mb).high.isEmpty, "large memory")
check(run(5, seconds: 600).points.count == 41, "two minutes are kept")

let shares = run(40, seconds: 90).shares(cores: 10)
check(near(shares!.cpu, 4) && near(shares!.parts["app"]!, 4) && UseMeter().shares(cores: 10) == nil, "40% of one core is 4% of a Mac with ten")
var burst = run(0, seconds: 30)
burst.take([P(pid: 1, part: "app", bytes: mb, cpu: 3, began: 0)], at: 33)
check(near(burst.shares(cores: 10)!.cpu, 2.5) && near(burst.cpu!, 100), "over ten seconds, as the list of apps: one busy moment does not fill it")

let noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12))!, ms = { (d: Date) in Int(d.timeIntervalSince1970 * 1000) }
let hands = HandsCount.week([["e": "hotkey.clip", "t": ms(noon)], ["e": "hotkey.translate", "t": ms(noon)], ["e": "translate.engine", "ok": true, "t": ms(noon.addingTimeInterval(-86400))],
                             ["e": "translate.engine", "ok": false, "t": ms(noon)], ["e": "selection", "t": ms(noon)], ["e": "hotkey.clip", "t": ms(noon.addingTimeInterval(-7 * 86400))]], end: noon, calendar: cal)
check(hands.count == 7 && hands[6]["keys"] as? Int == 2 && hands[6]["translations"] as? Int == 0 && hands[5]["translations"] as? Int == 1 && hands[0]["keys"] as? Int == 0, "seven days of help, failures left out")

print("Own use: \(passed) right, \(failed) wrong")
exit(failed == 0 ? 0 : 1)
