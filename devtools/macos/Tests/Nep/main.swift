import Foundation

// Nếp in Dev Buddy (Nep/): the real nep-core.js in JavaScriptCore, a temp folder for the file, a pinned clock.
// Usage: run-nep-tests path/to/nep-core.js

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAIL \(what)") } }

let scriptPath = CommandLine.arguments.dropFirst().first ?? "Nep/nep-core.js"
guard let script = try? String(contentsOfFile: scriptPath, encoding: .utf8) else { print("no \(scriptPath)"); exit(1) }
var n = 0
let makeCore = { NepCore(script: script, uuid: { n += 1; return String(format: "00000000-0000-4000-8000-%012d", n) }) }
guard let core = makeCore() else { print("FAIL nep-core.js does not load"); exit(1) }

let now = "2026-12-20T14:00:00.000Z"
let pinned = ISO8601DateFormatter().date(from: "2026-12-20T14:00:00Z")!

// The core
check(NepCore(script: "var x = ;") == nil, "a broken script gives no core")
check(NepCore(script: "var NepCore = {}") == nil, "a script without run gives no core")
check(core.commandNames.contains("createHabitFromDraft") && core.commandNames.contains("logDay"), "commands are listed")
guard let demo = core.demo(now: now).body.flatMap(nepDocument) else { print("FAIL demo"); exit(1) }
let habits = core.today(demo, now: now).body?["habits"] as? [[String: Any]] ?? []
check(!habits.isEmpty, "the demo day has habits")
check(habits.contains { $0["text"] as? String == "Mở sách, đọc 1 trang" && $0["after"] as? String == "Pha cà phê" }, "a habit says what it follows")
let reading = (core.identities(demo, now: now).body?["identities"] as? [[String: Any]] ?? []).first { $0["statement"] as? String == "đọc sách" }
check(reading?["total"] as? Int == 38, "an identity counts its votes")
if case .failed(let code, _) = core.run(demo, command: "pauseHabit", input: ["id": "nope"], now: now) { check(code == "NOT_FOUND", "a domain error keeps its code") } else { check(false, "an unknown habit is refused") }
if case .failed(let code, _) = core.run(demo, command: "constructor", input: [String: Any](), now: now) { check(code == "UNKNOWN_COMMAND", "only commands run") } else { check(false, "constructor is not a command") }
if case .failed(let code, _) = core.load("{\"schemaVersion\":999}") { check(code == "SCHEMA_NEWER", "a newer document is named") } else { check(false, "a newer document is refused") }

// The store
let fm = FileManager.default
func tempDir() -> URL {
    let d = fm.temporaryDirectory.appendingPathComponent("nep-tests-\(UUID().uuidString)", isDirectory: true)
    try! fm.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

do {
    let dir = tempDir()
    let store = NepStore(core: core, directory: dir, clock: { pinned })
    check(store.state == .ready, "no file: a new, empty store")
    check(!fm.fileExists(atPath: store.url.path), "nothing is written before a change")
    check(store.apply("upsertIdentity", input: ["statement": "chạy bộ"], undoLabel: "Thêm") == .changed, "a change is applied")
    check(fm.fileExists(atPath: store.url.path), "a change is saved")
    let perms = (try? fm.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? Int) ?? 0
    check(perms == 0o600, "the file is only the user's")
    let reopened = NepStore(core: core, directory: dir, clock: { pinned })
    check(reopened.document == store.document, "the saved document reads back the same")
    check(store.revertUndo(), "the labelled change can be undone")
    check((store.identities().body?["identities"] as? [Any])?.isEmpty == true, "undo takes the identity away")
    check(!store.revertUndo(), "undo works once")
    if case .refused(let code, _) = store.apply("pauseHabit", input: ["id": "x"]) { check(code == "NOT_FOUND", "a refused command says why") } else { check(false, "a refused command is refused") }
}

do {
    let dir = tempDir()
    let file = dir.appendingPathComponent("nep.json")
    try! "not json".write(to: file, atomically: true, encoding: .utf8)
    let store = NepStore(core: core, directory: dir, clock: { pinned })
    if case .readOnly = store.state { check(true, "") } else { check(false, "a damaged file opens read-only") }
    if case .refused = store.apply("upsertIdentity", input: ["statement": "x"]) { check(true, "") } else { check(false, "read-only refuses changes") }
    check((try? String(contentsOf: file, encoding: .utf8)) == "not json", "a damaged file is never overwritten")
}

do {
    let dir = tempDir()
    try! demo.write(to: dir.appendingPathComponent("nep.json"), atomically: true, encoding: .utf8)
    let store = NepStore(core: core, directory: dir, clock: { pinned })
    let id = habits[0]["id"] as! String
    let rev = { (try? JSONSerialization.jsonObject(with: Data(store.document.utf8)) as? [String: Any])?["rev"] as? Int ?? -1 }
    let r0 = rev()
    check(store.apply("pauseHabit", input: ["id": id]) == .changed && rev() == r0 + 1, "a change raises rev by one")
    check(store.undo == nil, "an unlabelled change cannot be undone")
    check(store.apply("pauseHabit", input: ["id": id]) != .changed, "pausing twice changes nothing more")
}

// The chat: context, an offer's button words, and carrying it out when pressed
do {
    let dir = tempDir()
    let store = NepStore(core: core, directory: dir, clock: { pinned })
    check(store.chatContext()?.contains("No identities and no habits yet.") == true, "an empty store tells the chat so")
    let new = #"{"do":"new","identity":"khỏe mạnh","text":"Vươn vai","after":"Push code xong","where":"bàn làm việc"}"#
    if case .success(let title) = store.preview(offer: new, lang: "vi") {
        check(title == "Thêm thói quen “Vươn vai” sau “Push code xong”, bàn làm việc", "a new habit's button names it")
    } else { check(false, "a full new habit can be offered") }
    check(!fm.fileExists(atPath: store.url.path), "a preview writes nothing")
    if case .failure(let r) = store.preview(offer: #"{"do":"new","identity":"x","text":"y","after":"z"}"#, lang: "vi") {
        check(r.code == "INVALID_INPUT", "a new habit without a place is refused")
    } else { check(false, "a new habit needs a place") }
    check(store.accept(offer: new, lang: "en") == .changed, "a pressed offer is carried out")
    check(store.undo?.label == "Add the habit “Vươn vai” after “Push code xong”, bàn làm việc", "it can be undone under its button's words")
    check(store.chatContext()?.contains("- “Vươn vai”: after “Push code xong”; where: bàn làm việc") == true, "the chat sees the new habit")
    check(store.accept(offer: #"{"do":"log","habit":"vươn vai"}"#, lang: "vi") == .changed, "logging a habit by its words")
    check(store.chatContext()?.contains("today: done") == true, "the chat sees it was done today")
    if case .refused(let code, _) = store.accept(offer: #"{"do":"pause","habit":"bơi"}"#, lang: "vi") { check(code == "NOT_FOUND", "words that fit no habit are refused") } else { check(false, "an unknown habit is refused") }
}

print(failed == 0 ? "OK — \(passed) Nếp checks passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
