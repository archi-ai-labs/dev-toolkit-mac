import Foundation

var checks = 0, failures = 0
func check(_ ok: Bool, _ what: String) { checks += 1; if !ok { failures += 1; print("✗ \(what)") } }

// What a click on a notification opens.
do {
    func t(_ id: String, _ category: String = "", _ session: String? = nil, _ action: String? = nil) -> Notice.Target? { Notice.target(id: id, category: category, session: session, action: action) }
    check(t(Notice.health + "swap.used") == .health("swap.used") && t(Notice.health + "proc.ram:Some App") == .health("proc.ram:Some App"), "a health alert: the Health page at that alert")
    check(t(Notice.waiting + "1", "", "local_ab") == .session("local_ab") && t(Notice.waiting + "1", "", "host:app") == .session("host:app"), "a waiting session: that session")
    check(t(Notice.waiting + "1") == .sessions && t(Notice.waiting + "1", "", "https://x.example") == .sessions, "a session that cannot be opened: the list of them")
    check(t("tunnel-open", Notice.link) == .ports, "a shared link: Ports")
    check(t("update-9.9.9", Notice.update) == .about && t("update-9.9.9", Notice.update, nil, Notice.updateNow) == .update && t("update-9.9.9", Notice.update, nil, Notice.updateLater) == nil, "an update: About, its button installs, Later does nothing")
    check(t("something") == .home && t("something", "", nil, "close") == nil, "another kind: the panel; another button: nothing")
    check(Notice.link(session: "local_0a1b-2c")?.absoluteString == "claude://code/local_0a1b-2c", "the link goes straight to the session")
    check(["", "local_", "host:app", "local_a/../new?q=x", "local_a b", "local_é", "local_" + String(repeating: "a", count: 200)].allSatisfy { Notice.link(session: $0) == nil }, "no link for anything that is not a plain id")
    check(["update-9": Notice.update, "tunnel-open": Notice.link, Notice.health + "swap": "", Notice.waiting + "1": "", "x": ""].map { Notice.kind(id: $0.key, category: $0.value) }.sorted() == ["health", "link", "other", "update", "waiting"], "the kind that is logged")
    check(Notice.Target.session("local_ab").name == "session" && Notice.Target.session("host:cursor").name == "app" && Notice.Target.health("proc.ram:Some App").name == "health", "the log has no id and no app name")
    check(Notice.isDock(at: 100, heard: nil) && Notice.isDock(at: 100, heard: 60) && !Notice.isDock(at: 100, heard: 100.1) && !Notice.isDock(at: 100, heard: 99.9), "the Dock, or the notification just before or after")
}

// The button that switches a kind off.
do {
    let all: [(String, String, NoticeKind)] = [("claude-waiting-1", "claude.waiting", .waiting), ("mac-health.swap", "mac.health", .health), ("tunnel-open", Notice.link, .link), ("update-9", Notice.update, .update)]
    for (id, category, kind) in all {
        check(kind.category == category && Notice.target(id: id, category: category, action: Notice.off) == .mute(kind), "\(kind): its button switches it off")
        check(Notice.target(id: id, category: category) != .mute(kind), "\(kind): a click does not")
    }
    check(Notice.target(id: "claude-waiting-1", action: Notice.off) == .mute(.waiting) && Notice.target(id: "x", action: Notice.off) == nil, "sent by an older version, or of no known kind")
    check(Notice.target(id: Notice.waiting + Notice.several, category: "claude.waiting") == .sessions, "several sessions: the list")
}

// The switches.
do {
    let name = "devbuddy.notices.test", d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name); defer { d.removePersistentDomain(forName: name) }
    check(!NoticeKind.waiting.on(d) && NoticeKind.health.on(d) && NoticeKind.link.on(d) && NoticeKind.update.on(d), "as before there was a page: sessions are asked for, the rest is on")
    d.set(true, forKey: "notifyWaitingSessions"); d.set(false, forKey: "notifyHealthAlerts")
    check(NoticeKind.waiting.on(d) && !NoticeKind.health.on(d), "what was chosen in the old place stays")
    d.set(false, forKey: NoticeKind.allKey)
    check(NoticeKind.allCases.allSatisfy { !$0.on(d) }, "all off: none")
    check(NoticeKind.waiting.chosen(d) && !NoticeKind.health.chosen(d), "all off keeps each choice")
    d.set(true, forKey: NoticeKind.allKey)
    check(NoticeKind.allCases.filter { $0.on(d) } == [.waiting, .link, .update], "all on again: the same ones as before")
}

// How often a waiting session rings. A reading every 30 seconds.
do {
    var r = WaitRing()
    check(r.next(["a"], now: 0) == [], "already waiting at the first look")
    check(r.next(["a", "b"], now: 30) == ["b"], "a new one rings at once")
    check(r.next(["a", "b"], now: 60) == [], "once for one wait")
    check(r.next(["a"], now: 90) == [] && r.next(["a", "b"], now: 120) == [], "answered and back after a minute: quiet")
    check(r.next(["a", "b", "c"], now: 150) == [], "another one two minutes after the last ring: held")
    check(r.next(["a", "b", "c", "d"], now: 300) == [], "still inside the five minutes")
    check(r.next(["a", "b", "c", "d"], now: 330) == ["c", "d"], "then those held come together, in the order of the list")
    check(r.next(["a", "b", "c", "d"], now: 900) == [], "b is still inside its fifteen minutes")
    check(r.next(["a", "b", "c", "d"], now: 930) == ["b"], "b came back and is still waiting: told after fifteen")
    check(r.next(["a", "b", "c", "d"], now: 5_000) == [], "nothing new: nothing said")
    check(r.next([], now: 5_030) == [] && r.next(["e"], now: 5_060) == ["e"], "a new one after a quiet hour")
    check(r.next(["e", "f"], now: 5_090) == [] && r.next(["e"], now: 5_120) == [] && r.next(["e"], now: 5_400) == [], "answered while held: never told")
    r.forget()
    check(r.next(["g", "h"], now: 9_000) == [] && r.next(["g", "h"], now: 9_400) == [], "the server was away: a first look again")
    check(r.next(["g", "h", "i"], on: false, now: 9_430) == [] && r.next(["g", "h", "i"], now: 9_800) == [], "switched off: noted in silence, no flood when it is on again")
    check(r.next(["g", "h", "i", "j"], now: 9_830) == ["j"] && r.next(["g", "k"], now: 100) == ["k"], "the clock set back does not silence it")

    // Busy: twelve sessions that wait, are answered and wait again, for two hours.
    var busy = WaitRing(), rings: [Double] = [], each: [String: [Double]] = [:]
    for step in 0..<240 {
        let now = Double(step) * 30, waiting = (0..<12).filter { (step + $0 * 3) % 8 < 5 }.map { "s\($0)" }
        let told = busy.next(waiting, now: now)
        if !told.isEmpty { rings.append(now) }
        for id in told { each[id, default: []].append(now) }
    }
    check(rings.count <= 24 && zip(rings, rings.dropFirst()).allSatisfy { $1 - $0 >= 300 }, "at most one in five minutes")
    check(each.count == 12 && each.values.allSatisfy { zip($0, $0.dropFirst()).allSatisfy { $1 - $0 >= 900 } }, "each at most once in fifteen, and none is forgotten")
}

// The history file.
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("notices-\(UUID().uuidString)"), log = NoticeLog(file: dir.appendingPathComponent("notices.jsonl"))
    defer { try? FileManager.default.removeItem(at: dir) }
    func e(_ at: Double, _ id: String = "claude-waiting-1", _ title: String = "Tên phiên \"có\"\ndòng hai") -> NoticeLog.Entry { .init(at: at, id: id, category: "claude.waiting", session: "local_1", title: title, detail: "") }
    let now = 1_800_000_000.0, day = 86_400.0
    check(log.entries(now: now).isEmpty, "it starts empty")
    log.add([e(now - 60)]); log.add([e(now, "mac-health.swap")])
    check(log.entries(now: now) == [e(now - 60), e(now, "mac-health.swap")], "what went in comes out, new lines and quotes too")
    check((try? FileManager.default.attributesOfItem(atPath: log.file.path)[.posixPermissions]) as? Int == 0o600, "only the user can read it")
    try? FileHandle(forWritingTo: log.file).seekToEnd()
    if let h = try? FileHandle(forWritingTo: log.file) { _ = try? h.seekToEnd(); try? h.write(contentsOf: Data("not json\n".utf8)); try? h.close() }
    log.add([e(now + 1)])
    check(log.entries(now: now + 1).count == 3, "a broken line is passed over")
    check(log.entries(now: now + 31 * day).isEmpty, "nothing older than 30 days is shown")
    log.add([e(now + 31 * day)])
    check((try? String(contentsOf: log.file, encoding: .utf8))?.split(separator: "\n").count == 1, "and it leaves the file")
    log.add((0..<(NoticeLog.most + 50)).map { e(now + 31 * day + Double($0)) })
    check(log.entries(now: now + 32 * day).count == NoticeLog.most && log.entries(now: now + 32 * day).last?.at == now + 31 * day + Double(NoticeLog.most + 49), "never more than so many, the newest stay")
    log.clear()
    check(log.entries(now: now).isEmpty && (try? Data(contentsOf: log.file))?.isEmpty == true, "cleared")
    DispatchQueue.concurrentPerform(iterations: 40) { log.add([e(now + Double($0), "claude-waiting-\($0)")]) }
    check(log.entries(now: now + 40).count == 40, "several at once: none is lost")

    var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    let noon = c.startOfDay(for: Date(timeIntervalSince1970: now)).timeIntervalSince1970 + 43_200
    let rows = NoticeLog.rows([e(noon - day), e(noon, "claude-waiting-1", "old name"), e(noon + 10, "mac-health.swap"), e(noon + 20, "claude-waiting-1", "new name")], calendar: c)
    check(rows.map(\.count) == [2, 1, 1] && rows[0].entry.title == "new name" && rows[1].entry.id == "mac-health.swap" && rows[2].entry.at == noon - day, "newest first, one row for a session in a day, the last words")
}

print(failures == 0 ? "OK — \(checks) notification checks passed" : "\(failures)/\(checks) notification checks FAILED")
exit(failures == 0 ? 0 : 1)
