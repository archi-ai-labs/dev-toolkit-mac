import Foundation

// The habits in Dev Buddy (Habits/): the real habit-core.js in JavaScriptCore, a temp folder for the file, a pinned clock.
// Usage: run-habit-tests path/to/habit-core.js

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAIL \(what)") } }

let scriptPath = CommandLine.arguments.dropFirst().first ?? "Habits/habit-core.js"
guard let script = try? String(contentsOfFile: scriptPath, encoding: .utf8) else { print("no \(scriptPath)"); exit(1) }
var n = 0
let makeCore = { HabitCore(script: script, uuid: { n += 1; return String(format: "00000000-0000-4000-8000-%012d", n) }) }
guard let core = makeCore() else { print("FAIL habit-core.js does not load"); exit(1) }

let now = "2026-12-20T14:00:00.000Z"
let pinned = ISO8601DateFormatter().date(from: "2026-12-20T14:00:00Z")!

// The core
check(HabitCore(script: "var x = ;") == nil, "a broken script gives no core")
check(HabitCore(script: "var HabitCore = {}") == nil, "a script without run gives no core")

// Let go when nobody asks for a while, and back with the next question.
do {
    func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("habits-rest-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let resting = HabitCore(script: script, rest: 0.3)!
    let store = HabitStore(core: resting, directory: dir, clock: { pinned })
    check(store.apply("upsertIdentity", input: ["statement": "a reader"]) == .changed, "a goal is added")
    let doc = store.document, file = try? Data(contentsOf: store.url)
    spin(0.15); _ = store.today(); spin(0.2)
    check(resting.isLoaded, "a question in between keeps the rules")
    spin(0.4)
    check(!resting.isLoaded, "they go after a while without one")
    check(store.document == doc && (try? Data(contentsOf: store.url)) == file, "the habits and their file are as they were")
    check(store.today().body != nil && resting.isLoaded, "the next question has its answer at once")
    spin(0.6)
    check(!resting.isLoaded && resting.commandNames == core.commandNames, "and again, with the same commands")
    let fresh = HabitStore(core: core, directory: dir, clock: { pinned })
    check(fresh.document == doc && fresh.state == .ready, "another copy reads the same habits")
    check(core.isLoaded, "without a time to rest they stay")
}
check(core.commandNames.contains("createHabitFromDraft") && core.commandNames.contains("logDay"), "commands are listed")
guard let demo = core.demo(now: now).body.flatMap(habitDocument) else { print("FAIL demo"); exit(1) }
let habits = core.today(demo, now: now).body?["habits"] as? [[String: Any]] ?? []
check(!habits.isEmpty, "the demo day has habits")
check(habits.contains { $0["text"] as? String == "Mở sách, đọc 1 trang" && $0["after"] as? String == "Pha cà phê" }, "a habit says what it follows")
let reading = (core.identities(demo, now: now).body?["identities"] as? [[String: Any]] ?? []).first { $0["statement"] as? String == "đọc sách" }
check(reading?["total"] as? Int == 38, "an identity counts its votes")
// The chat's view of today, read from the real core: what HabitDone and the offline answer work on.
let todays = habits.compactMap(HabitToday.init(core:))
check(todays.count == habits.count && todays.first { $0.text == "Mở sách, đọc 1 trang" }?.after == "Pha cà phê", "today() reads into HabitToday")
check(HabitDone.match("đọc sách rồi nhé", habits: todays)?.text == "Mở sách, đọc 1 trang", "a habit done is found among the real demo habits")
if let h = HabitDone.match("đọc sách rồi nhé", habits: todays), case .ok(let body) = core.offer(demo, offer: HabitDone.offer(h), lang: "vi", now: now) {
    check(body["changed"] as? Bool == true && !(body["title"] as? String ?? "").isEmpty, "its log offer is one the core carries out")
} else { check(false, "the log offer works on the demo") }
var draft = HabitDraft([.identity: "Người khoẻ mạnh", .after: "Đánh răng", .place: "Phòng khách"])
check(draft.offer == nil, "a draft with a part missing makes no offer")
draft.parts[.text] = "Trải thảm tập"
if let o = draft.offer, case .ok(let body) = core.offer(demo, offer: o, lang: "vi", now: now) {
    check(body["changed"] as? Bool == true, "a complete draft is a new habit the core accepts")
} else { check(false, "a complete draft's offer works on the demo") }
if case .failed(let code, _) = core.offer(demo, offer: #"{"do":"move","habit":"tập gym","after":"Ăn trưa"}"#, lang: "vi", now: now) {
    check(code == "NOT_FOUND", "an offer naming no habit is NOT_FOUND, so the chat asks which one")
} else { check(false, "an unknown habit is refused") }
if case .failed(let code, _) = core.run(demo, command: "pauseHabit", input: ["id": "nope"], now: now) { check(code == "NOT_FOUND", "a domain error keeps its code") } else { check(false, "an unknown habit is refused") }
if case .failed(let code, _) = core.run(demo, command: "constructor", input: [String: Any](), now: now) { check(code == "UNKNOWN_COMMAND", "only commands run") } else { check(false, "constructor is not a command") }
if case .failed(let code, _) = core.load("{\"schemaVersion\":999}") { check(code == "SCHEMA_NEWER", "a newer document is named") } else { check(false, "a newer document is refused") }

// The store
let fm = FileManager.default
func tempDir() -> URL {
    let d = fm.temporaryDirectory.appendingPathComponent("habit-tests-\(UUID().uuidString)", isDirectory: true)
    try! fm.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

do {
    let dir = tempDir()
    let store = HabitStore(core: core, directory: dir, clock: { pinned })
    check(store.state == .ready, "no file: a new, empty store")
    check(!fm.fileExists(atPath: store.url.path), "nothing is written before a change")
    check(store.apply("upsertIdentity", input: ["statement": "chạy bộ"], undoLabel: "Thêm") == .changed, "a change is applied")
    check(fm.fileExists(atPath: store.url.path), "a change is saved")
    let perms = (try? fm.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? Int) ?? 0
    check(perms == 0o600, "the file is only the user's")
    let reopened = HabitStore(core: core, directory: dir, clock: { pinned })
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
    let store = HabitStore(core: core, directory: dir, clock: { pinned })
    if case .readOnly = store.state { check(true, "") } else { check(false, "a damaged file opens read-only") }
    if case .refused = store.apply("upsertIdentity", input: ["statement": "x"]) { check(true, "") } else { check(false, "read-only refuses changes") }
    check((try? String(contentsOf: file, encoding: .utf8)) == "not json", "a damaged file is never overwritten")
}

do {
    let dir = tempDir()
    try! demo.write(to: dir.appendingPathComponent("nep.json"), atomically: true, encoding: .utf8)
    let store = HabitStore(core: core, directory: dir, clock: { pinned })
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
    let store = HabitStore(core: core, directory: dir, clock: { pinned })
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

// The Habits tab: the same file through the keys the web app uses
do {
    let dir = tempDir()
    let store = HabitStore(core: core, directory: dir, clock: { pinned })
    var told: [Int64] = []
    store.onChange = { told.append($0) }
    check(store.value(HabitStore.documentKey) == nil && store.keys(prefix: "nep:").isEmpty, "a first run has no document for the tab")
    try? store.setValue("nep:draft", "{\"x\":1}")
    check(store.value("nep:draft") == "{\"x\":1}" && store.keys(prefix: "nep:draft") == ["nep:draft"], "other keys are kept")
    check(HabitStore(core: core, directory: dir, clock: { pinned }).value("nep:draft") == "{\"x\":1}", "other keys survive a restart")
    // The tab writes the demo document as the person's own: it is checked and becomes the store's document
    do { try store.setValue(HabitStore.documentKey, demo); check(true, "") } catch { check(false, "the tab can write a valid document") }
    check(store.value(HabitStore.documentKey) != nil && store.keys(prefix: "nep:data").contains(HabitStore.documentKey), "the document is the tab's once written")
    check(store.chatContext()?.contains("đọc sách") == true, "the chat reads what the tab wrote")
    check(told.isEmpty, "a write from the tab is not told back to it")
    // The chat changes it: the tab is told the new rev, and an older write from the tab is refused
    let before = store.document
    check(store.accept(offer: #"{"do":"pause","habit":"Mở sách, đọc 1 trang"}"#, lang: "vi") == .changed, "the chat changes the same document")
    check(told == [HabitStore.rev(of: store.document)!], "the tab is told the chat's rev")
    do { try store.setValue(HabitStore.documentKey, before); check(false, "an older write from the tab is refused") }
    catch let r as HabitRefusal { check(r.code == "STALE", "the tab's older write is refused as stale") } catch { check(false, "stale") }
    check(told.count == 2, "a refused write tells the tab to read again")
    do { try store.setValue(HabitStore.documentKey, "not json"); check(false, "a broken document is refused") } catch { check(true, "") }
    try? store.removeValue(HabitStore.documentKey)
    check(store.value(HabitStore.documentKey) != nil, "the tab never deletes the document")
    try? store.removeValue("nep:draft")
    check(store.value("nep:draft") == nil, "other keys can be removed")
}

// Personal › Today: the tick, and the week it shows.
do {
    let dir = tempDir()
    try! demo.write(to: dir.appendingPathComponent("nep.json"), atomically: true, encoding: .utf8)
    let store = HabitStore(core: core, directory: dir, clock: { pinned })
    let first = (store.today().body?["habits"] as? [[String: Any]])?.first { $0["today"] as? String == "pending" }
    guard let id = first?["id"] as? String else { check(false, "a habit waits today"); exit(1) }
    func state() -> (today: String?, week: [String]) {
        let h = (store.today().body?["habits"] as? [[String: Any]])?.first { $0["id"] as? String == id }
        return (h?["today"] as? String, h?["week"] as? [String] ?? [])
    }
    check(state().week.count == 7 && state().week.last == "pending", "each habit has seven days, today last")
    check(Set(state().week.dropLast()).isSubset(of: ["done", "skipped", "missed", "implicitMiss", "unconfirmed", "notCounted"]), "past days carry a day status")
    var told: Int64?
    store.onChange = { told = $0 }
    check(store.mark(habit: id, done: true) == .changed && state().today == "done" && state().week.last == "done", "the tick logs it done today")
    check(told != nil, "an open Habits tab is told")
    check(store.mark(habit: id, done: true) == .same, "ticking twice changes nothing")
    check(store.mark(habit: id, done: false) == .changed && state().today == "pending", "unticking takes the check-in away")
    check(store.mark(habit: id, done: false) == .same, "unticking twice changes nothing")
    if case .refused(let code, _) = store.mark(habit: "nope", done: true) { check(code == "NOT_FOUND", "an unknown habit is refused") } else { check(false, "an unknown habit cannot be ticked") }
}

// The tab's files: only inside its folder
do {
    let root = tempDir()
    let h = HabitSchemeHandler(root: root)
    check(h.file(for: URL(string: "habits-app://app/index.html")!)?.lastPathComponent == "index.html", "a file inside is served")
    check(h.file(for: URL(string: "habits-app://app/")!)?.lastPathComponent == "index.html", "the root is the page")
    check(h.file(for: URL(string: "habits-app://app/../../etc/passwd")!) == nil, "nothing outside the folder")
    check(h.file(for: URL(string: "habits-app://app/assets/%2E%2E/%2E%2E/x")!) == nil, "nor through encoded dots")
    check(h.file(for: URL(string: "habits-app://other/index.html")!) == nil && h.file(for: URL(string: "file:///etc/hosts")!) == nil, "only its own scheme and host")
}

// What the page may put in the buddy's box: some words, never a whole document
do {
    check(HabitPageBridge.words("Thêm thói quen: ") == "Thêm thói quen: ", "the words go through as they are")
    check(HabitPageBridge.words("") == nil && HabitPageBridge.words(nil) == nil && HabitPageBridge.words(3) == nil, "no words, no chat")
    check(HabitPageBridge.words(String(repeating: "a", count: 900))?.count == 500, "long words are cut")
}

print(failed == 0 ? "OK — \(passed) habit checks passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
