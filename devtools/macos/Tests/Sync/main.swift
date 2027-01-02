import Foundation

// The rules of two Macs in step (Sync/SyncCore.swift): made-up Macs, no network, no settings.

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAIL \(what)") } }
func d(_ s: String) -> Data { Data(s.utf8) }
func command(_ id: String, _ text: String) -> Data { try! JSONSerialization.data(withJSONObject: ["id": id, "text": text], options: .sortedKeys) }

/// A Mac with its settings. `drops`: an older version that stores less than it is sent.
final class Mac {
    let id: String; var has: [String: Data], book: SyncBook!, clock: Double
    var broken: Set<SyncGroup> = [], blank: Set<String> = [], held: Set<String> = [], drops = false
    init(_ id: String, _ has: [String: Data], clock: Double = 1_000_000) { self.id = id; self.has = has; self.clock = clock }
    var now: SyncNow {
        var n = SyncNow(held: held, blank: blank)
        for g in SyncGroup.allCases where !broken.contains(g) { n.groups[g] = has.filter { SyncGroup.of($0.key) == g && !held.contains($0.key) } }
        return n
    }
    func pair(_ other: Mac, leads: Bool) { book = SyncBook(me: id, mac: .init(id: other.id, name: other.id, host: "", route: "", mine: true), leads: leads, now: now, at: clock) }
    func apply(_ c: [String: Data?]) {
        for (k, v) in c { has[k] = drops ? v.map { _ in d("less") } : v }
        book.applied(c.keys, now: now)
    }
    func edit(_ k: String, _ v: Data?) { clock += 1; has[k] = v; book.look(now, at: clock) }
}
/// One exchange, `a` calling. `cut`: the line breaks after the answer, before the last word.
func meet(_ a: Mac, _ b: Mac, cut: Bool = false) {
    a.clock += 1; b.clock += 1
    a.book.look(a.now, at: a.clock); b.book.look(b.now, at: b.clock)
    let p = SyncPack.read(a.book.pack(app: "1", now: a.now).data())!
    b.apply(b.book.take(p, now: b.now, at: b.clock))
    var r = b.book.pack(app: "1", now: b.now); r.marks = b.book.marks(b.now)
    let q = SyncPack.read(r.data())!
    a.apply(a.book.take(q, now: a.now, at: a.clock))
    let end = a.book.marks(a.now).data()
    a.book.settled(q, at: a.clock); a.book.confirmed(q.marks!, at: a.clock)
    wire += [p.data(), q.data(), end]
    if !cut { b.book.settled(q, at: b.clock); b.book.confirmed(SyncMarks.read(end)!, at: b.clock) }
}
/// Every byte that left either Mac, and the same with the base64 of the values taken apart.
var wire: [Data] = []
func told(_ s: String) -> Bool {
    wire.contains { w in
        if String(decoding: w, as: UTF8.self).replacingOccurrences(of: "\\/", with: "/").contains(s) { return true }
        return (SyncPack.read(w)?.items.values.compactMap(\.v) ?? []).contains { String(decoding: $0, as: UTF8.self).contains(s) }
    }
}
/// The first exchanges, as the app makes them: until nothing is new.
func join(_ a: Mac, _ b: Mac) { for _ in 0..<4 { meet(a, b) } }
func two(_ x: [String: Data], _ y: [String: Data], skew: Double = 0) -> (Mac, Mac) {
    let a = Mac("aaaa", x), b = Mac("bbbb", y, clock: 1_000_000 + skew)
    a.pair(b, leads: true); b.pair(a, leads: false)
    return (a, b)
}

// MARK: The first time
do {
    let (a, b) = two(["look.theme": d("smoke"), "command.1": command("1", "ls"), "command.2": command("2", "top")],
                     ["look.theme": d("paper"), "keys.clip": d("v"), "command.8": command("8", "ls"), "command.9": command("9", "df")])
    meet(b, a); check(b.book.waiting(b.now) == 1, "the double that was put away is still to be told")
    join(b, a)
    check(a.has == b.has, "both the same")
    check(a.has["look.theme"] == d("smoke"), "the theme of the Mac chosen")
    check(a.has["keys.clip"] == d("v"), "what only the other Mac has is kept")
    check(a.has["command.9"] != nil && a.has["command.2"] != nil, "commands of both")
    check(a.has.values.filter { String(decoding: $0, as: UTF8.self).contains("\"ls\"") }.count == 1, "the same command on both is there once")
    check((a.book.lines + b.book.lines).allSatisfy { $0.parts != nil }, "joining is not a list of edits")
    let look = b.book.lines.first { $0.key == "look" }
    check(look?.theirs == true && look?.parts == [.init(key: "look.theme", before: d("paper"), after: d("smoke"))], "it is listed by group: the theme came from the other Mac")
    check(b.book.lines.first { $0.key == "commands" && $0.theirs }?.parts?.map(\.key) == ["command.1", "command.2", "command.8"], "commands that came, and the double that went")
    check(a.book.lines.first { $0.key == "commands" && $0.theirs }?.parts?.map(\.key) == ["command.9"] && a.book.lines.contains { $0.key == "look" } == false, "only what came is listed on the other Mac")
    check(a.book.lines.first { $0.key == "commands" && $0.theirs }?.back.isEmpty == true, "commands that came are not taken back from here: that would remove them over there")
    check(a.book.waiting(a.now) == 0 && b.book.waiting(b.now) == 0, "nothing waits")
    let c = b.book.undoAll(b.now); b.apply(c)
    check(b.has == ["look.theme": d("paper"), "keys.clip": d("v"), "command.8": command("8", "ls"), "command.9": command("9", "df")], "back to before the pair")
}
// The other Mac calls first: the same result.
do {
    let (a, b) = two(["look.theme": d("smoke"), "command.1": command("1", "ls")], ["look.theme": d("paper"), "command.8": command("8", "ls")])
    meet(a, b); meet(a, b)
    check(a.has == b.has && a.has == ["look.theme": d("smoke"), "command.1": command("1", "ls")], "whoever calls first")
}

// MARK: Edits
do {
    let (a, b) = two(["look.theme": d("x"), "command.1": command("1", "ls")], [:])
    join(a, b)
    b.edit("look.theme", d("y")); check(b.book.waiting(b.now) == 1, "an edit waits")
    meet(a, b); check(a.has["look.theme"] == d("y") && b.book.waiting(b.now) == 0, "an edit goes over")
    check(a.book.lines.first?.theirs == true && b.book.lines.first?.theirs == false, "listed on both")
    a.edit("command.1", nil); meet(b, a); check(b.has["command.1"] == nil, "a removal goes over"); meet(a, b); check(a.has["command.1"] == nil, "and does not come back")
    let back = b.book.undo(b.book.lines[0].id)!; for (k, v) in back { b.edit(k, v) }
    meet(a, b); check(a.has["command.1"] == command("1", "ls"), "a removal taken back comes back on both")
    for _ in 0..<5 { meet(a, b) }
    check(a.has == b.has && a.book.waiting(a.now) == 0, "quiet afterwards")
    check(a.book.items == b.book.items, "the same items with the same stamps")
}
// Both edited: the later one, the other kept in the list.
do {
    let (a, b) = two(["look.theme": d("x")], [:]); join(a, b)
    a.edit("look.theme", d("first")); b.clock += 10; b.edit("look.theme", d("second"))
    meet(a, b)
    check(a.has["look.theme"] == d("second") && b.has["look.theme"] == d("second"), "the later edit wins")
    check(a.book.lines.first?.clash == true && a.book.lines.first?.before == d("first"), "the earlier one can be had back")
    check(b.book.lines.contains { $0.clash } == false, "nothing was lost on the Mac that won")
}
// A clock an hour behind: an edit made after seeing the other one still wins.
do {
    let (a, b) = two(["look.theme": d("x")], [:], skew: -3600); join(a, b)
    a.edit("look.theme", d("y")); meet(a, b); b.edit("look.theme", d("z")); meet(a, b)
    check(a.has["look.theme"] == d("z"), "clocks that differ")
}
// Typing: one line, back to where it began.
do {
    let (a, b) = two(["look.theme": d("x")], [:]); join(a, b)
    for s in ["1", "12", "123"] { a.edit("look.theme", d(s)) }
    check(a.book.lines.filter { $0.parts == nil }.count == 1 && a.book.lines[0].before == d("x"), "one line for a run of edits")
}

// MARK: What must never happen
do {
    let (a, b) = two(["command.1": command("1", "ls"), "command.2": command("2", "df")], [:]); join(a, b)
    a.broken = [.commands]; meet(a, b); meet(b, a)
    check(b.has.count == 2, "a file that cannot be read removes nothing on the other Mac")
    b.edit("command.1", command("1", "ls -l")); meet(a, b)
    check(a.has["command.1"] == command("1", "ls"), "and is not written to")
    a.broken = []; meet(a, b)
    check(a.has["command.1"] == command("1", "ls -l"), "what came meanwhile is taken once it can be read")
}
do {
    let (a, b) = two(["command.1": command("1", "ls")], [:]); join(a, b)
    a.has["command.1"] = command("1", "secret"); a.held = ["command.1"]; meet(a, b)
    check(b.has["command.1"] == command("1", "ls"), "an item that holds a secret now is not sent, and not removed there")
    b.edit("command.1", command("1", "pwd")); meet(a, b)
    check(a.has["command.1"] == command("1", "secret"), "and not overwritten here")
    a.has["command.3"] = command("3", "secret too"); a.held.insert("command.3"); meet(a, b)
    check(b.has["command.3"] == nil && b.book.items["command.3"] == nil, "a new one with a secret is not told at all")
}
do {
    let (a, b) = two(["server.1": d("web")], [:]); join(a, b)
    check(b.has["server.1"] == nil && b.book.items["server.1"] == nil, "servers are not sent until switched on")
    a.book.groups.insert(.servers)
    // On the bytes that would leave this Mac, before that Mac ever said a word and after it said no.
    func bytes(_ m: Mac) -> String { let p = m.book.pack(app: "1", now: m.now); return String(decoding: p.data(), as: UTF8.self) + p.items.values.compactMap { $0.v.map { String(decoding: $0, as: UTF8.self) } }.joined() }
    let fresh = Mac("cccc", ["server.1": d("web"), "station.1": d("shop"), "look.theme": d("x")]); fresh.pair(b, leads: true); fresh.book.groups.insert(.servers)
    for m in [fresh, a] { check(!bytes(m).contains("server.1") && !bytes(m).contains("station.1") && !bytes(m).contains(d("web").base64EncodedString()) && !bytes(m).contains("web"), "on here, not on there: no byte of a server is sent") }
    check(bytes(fresh).contains("look.theme") && a.book.waiting(a.now) == 0, "the rest is sent, and a server nobody asked for is not waiting")
    meet(a, b); check(b.has["server.1"] == nil && b.book.items["server.1"] == nil, "nor taken until switched on there")
    b.book.groups.insert(.servers); meet(a, b); check(b.has["server.1"] == nil && a.book.waiting(a.now) == 1, "just switched on there: this Mac hears it, and has something to send now")
    meet(a, b); check(b.has["server.1"] == d("web") && a.book.waiting(a.now) == 0, "on both: sent")
    do { let (c, e) = two(["server.1": d("web")], [:]); join(c, e); c.book.groups.insert(.servers); meet(c, e); e.book.groups.insert(.servers); meet(e, c); check(e.has["server.1"] == d("web"), "the Mac that switches it on asks, and has them at once") }
    b.book.groups.remove(.servers); a.edit("server.1", nil); meet(a, b); check(b.has["server.1"] == d("web"), "off again: left alone")
}
do {
    let (a, b) = two(["command.1": command("1", "ls"), "look.theme": d("x")], [:]); join(a, b)
    a.has = [:]; a.blank = ["command"]; meet(a, b)
    check(b.has["command.1"] != nil && b.has["look.theme"] == d("x"), "a lost file or setting is not a removal")
    a.apply(a.book.lost(a.now)); a.blank = []; meet(a, b)
    check(a.has["command.1"] == command("1", "ls"), "and is written again")
}
// An older version that stores less of an item does not take the rest away from the newer one.
do {
    let (a, b) = two(["look.theme": d("full")], [:]); b.drops = true; meet(a, b); for _ in 0..<3 { meet(b, a) }
    check(a.has["look.theme"] == d("full") && b.has["look.theme"] == d("less"), "an older version edits nothing by storing less")
}
// Keys of a newer version pass through untouched.
do {
    let (a, b) = two(["look.theme": d("x")], [:]); join(a, b)
    b.book.items["future.1"] = SyncItem(v: d("?"), s: .init(at: 2_000_000, by: "bbbb")); meet(a, b)
    check(a.has["future.1"] == nil && a.book.items["future.1"]?.v == d("?"), "unknown keys are kept and not applied")
}
// A line that breaks at the end: nothing is lost, and it settles the next time.
do {
    let (a, b) = two(["look.theme": d("x")], [:]); meet(a, b, cut: true)
    check(b.has["look.theme"] == d("x"), "a broken end still brought it")
    b.edit("look.theme", d("y")); meet(a, b, cut: true); meet(b, a)
    check(a.has["look.theme"] == d("y") && a.book.waiting(a.now) + b.book.waiting(b.now) == 0, "settles the next time")
}
// Only there here, edited and removed at random on both, with breaks: always the same in the end.
do {
    var r = SystemRandomNumberGenerator()
    for _ in 0..<300 {
        let (a, b) = two(["look.a": d("1"), "command.1": command("1", "x")], ["look.a": d("2"), "command.2": command("2", "y")], skew: Double.random(in: -500...500, using: &r))
        for _ in 0..<12 {
            let m = Bool.random(using: &r) ? a : b, k = ["look.a", "look.b", "command.1", "command.2", "command.3"].randomElement(using: &r)!
            if Int.random(in: 0..<3, using: &r) == 0 { meet(a, b, cut: Bool.random(using: &r)) }
            else { m.edit(k, k.hasPrefix("command") && Bool.random(using: &r) ? nil : command(k, "\(Int.random(in: 0..<99, using: &r))")) }
        }
        meet(a, b); meet(b, a)
        if a.has != b.has || a.book.items != b.book.items { check(false, "random edits end the same"); break }
    }
    check(true, "random edits")
}

// MARK: Are they the same? Only what the other Mac confirmed
do {
    let (a, b) = two(["look.theme": d("x"), "command.1": command("1", "ls")], ["look.theme": d("y"), "command.2": command("2", "df")])
    check(a.book.tally(a.now).isEmpty && !a.book.same(a.now) && a.book.news(a.now, late: true) == nil, "nothing is called the same before the first word")
    join(a, b)
    for m in [a, b] {
        let t = m.book.tally(m.now)
        check(m.book.same(m.now) && t[.commands] == SyncTally(same: 2) && t[.look]?.same == 1 && t[.keys] == SyncTally(), "the same on both, counted by group")
        check(t[.servers] == nil, "a group that is off is not compared")
        let n = m.book.news(m.now); check(n?.same == 3 && n?.other == 0, "the end of the first exchange is told with the number")
        check(m.book.news(m.now) == nil && m.book.news(m.now, late: true) == nil, "once")
    }
    a.edit("look.theme", d("z")); check(!a.book.same(a.now) && a.book.tally(a.now)[.look]?.other == ["look.theme"], "an edit here is not the same until it is confirmed")
    check(b.book.same(b.now), "the other Mac has not heard of it")
    meet(a, b); check(a.book.same(a.now) && b.book.same(b.now), "and the same again after the exchange")
    check(a.book.news(a.now) == nil && b.book.news(b.now) == nil, "a later change makes no notice")
    check(a.book.lines.first?.parts == nil && a.book.lines.first?.key == "look.theme", "it is a line of its own")
}
// The first lines can be taken back: only what is still as it came.
do {
    let (a, b) = two(["look.theme": d("x"), "look.bar": d("1")], ["look.theme": d("y"), "look.bar": d("2")]); join(a, b)
    let id = b.book.lines.first { $0.key == "look" }!.id
    b.edit("look.bar", d("3"))
    let back = b.book.undo(id, b.now)!; check(back == ["look.theme": d("y")], "what was changed since stays")
    for (k, v) in back { b.edit(k, v) }; meet(b, a)
    check(a.has == ["look.theme": d("y"), "look.bar": d("3")] && a.has == b.has, "taken back on both")
}
// Another version that stores less, or a Mac that cannot take an item: never called the same.
do {
    let (a, b) = two(["look.theme": d("full"), "look.bar": d("1")], [:]); b.drops = true; join(a, b)
    check(!a.book.same(a.now) && !b.book.same(b.now) && a.book.tally(a.now)[.look]?.other == ["look.bar", "look.theme"], "sent and taken is not the same: a mismatch is seen on both")
    check(a.book.news(a.now) == nil, "and not told as finished")
    let n = a.book.news(a.now, late: true); check(n?.same == 0 && n?.other == 2, "a little later it is told as it is")
}
do {
    let (a, b) = two(["keys.clip": d("v"), "keys.open": d("o")], [:]); join(a, b)
    b.has["keys.clip"] = d("taken by another app"); b.book.applied(["keys.clip"], now: b.now); meet(a, b)
    check(a.book.tally(a.now)[.keys] == SyncTally(same: 1, other: ["keys.clip"]), "named: the one that differs")
}
// A group that is off on one side.
do {
    let (a, b) = two(["look.theme": d("x"), "keys.clip": d("v")], ["keys.clip": d("w")]); b.book.groups.remove(.keys); join(a, b)
    check(a.book.tally(a.now)[.keys] == nil && b.book.tally(b.now)[.keys] == nil, "off there: no result for it")
    check(a.book.same(a.now) && b.book.same(b.now) && b.has["keys.clip"] == d("w"), "the rest is the same")
    check(a.book.marks(a.now).items["keys.clip"] == nil && a.book.marks(a.now).groups.contains("keys") == false, "and no fingerprint of it is sent")
    b.book.groups.insert(.keys); check(!b.book.same(b.now), "just switched on: not confirmed yet")
    meet(b, a); meet(b, a); check(a.book.same(a.now) && b.book.same(b.now) && a.has == b.has, "then it is")
}
// Held back: counted here, and no trace of it in anything that is sent.
do {
    wire = []
    let secret = command("77", "mysql -pmadeup"), (a, b) = two(["command.1": command("1", "ls"), "command.77": secret], ["command.2": command("2", "df")])
    a.held = ["command.77"]; a.pair(b, leads: true); join(a, b); a.edit("command.1", command("1", "ls -l")); meet(b, a)
    check(a.book.same(a.now) && b.book.same(b.now) && a.book.tally(a.now)[.commands]?.same == 2, "what is held back is not compared")
    check(told("command.1") && told("ls -l") && told(SyncMarks.of(command("1", "ls -l"))), "the look at the wire sees what is sent")
    for s in ["command.77", "madeup", secret.base64EncodedString(), SyncMarks.of(secret), "kept", "held"] { check(!told(s), "on the wire: \(s.prefix(12))") }
    // A command both have, in which a password is written later.
    a.has["command.2"] = command("2", "df madeup"); a.held.insert("command.2"); meet(a, b)
    check(a.book.same(a.now) && !told("madeup") && !told(SyncMarks.of(a.has["command.2"]!)), "held back from now on, and still no trace")
    check(b.book.tally(b.now)[.commands]?.other == ["command.2"] && !b.book.same(b.now), "the other Mac does not call its old one the same")
}
// The other Mac is closed half-way: it has no last word, and does not claim one.
do {
    let (a, b) = two(["look.theme": d("x")], ["look.theme": d("y")]); meet(a, b, cut: true)
    check(b.book.checked == nil && b.book.tally(b.now).isEmpty && !b.book.same(b.now) && b.book.news(b.now, late: true) == nil, "cut off: nothing is confirmed there")
    join(a, b); check(a.book.same(a.now) && b.book.same(b.now) && b.book.news(b.now) != nil, "told once it is back")
    b.edit("look.theme", d("z")); meet(a, b, cut: true); check(!b.book.same(b.now), "a later change, cut off: not the same as far as this Mac knows")
    meet(a, b); check(b.book.same(b.now), "until the next time")
}
// A file that cannot be read has no result.
do {
    let (a, b) = two(["command.1": command("1", "ls")], [:]); join(a, b); a.broken = [.commands]; meet(a, b)
    check(a.book.tally(a.now)[.commands] == nil && b.book.tally(b.now)[.commands] == nil && !b.book.same(b.now), "unreadable: not confirmed on either Mac")
}
check(SyncMarks.read(d("{}")) == nil && SyncMarks.read(SyncMarks(items: ["a": String(repeating: "x", count: 65)]).data()) == nil, "marks that are none")

// MARK: Passwords inside a command
for c in ["mysql -u root -pS3cretPass99 shop", "mysqldump --password=abc db", "mysql --password abc", "sshpass -p abc ssh me@web.example", "curl -u me:abc https://x.example", "curl --user me:abc https://x.example",
          "git clone https://me:abc@git.example/a.git", "psql postgres://me:abc@db.example/shop", "export DB_PASSWORD=hunter2", "PGPASSWORD=abc psql -h db", "export GITHUB_TOKEN=abc", "API_KEY='abc' ./run",
          "redis-cli -h db -a abc", "docker login -u me -p abc reg.example", "curl -H 'Authorization: Bearer abcdef' https://x.example", "curl 'https://x.example/?api_key=abc'", "curl -d '{\"password\":\"abc\"}' https://x.example",
          "echo abc | sudo -S reboot", "sudo -S reboot <<< abc", "smbclient //nas/a -U me%abc", "mysql -e \"create user a identified by 'abc'\"", "zip -P abc a.zip b", "openssl enc -aes256 -k abc", "security unlock-keychain -p abc", "vault --db-password abc", "7z x a.7z -pabc", "secret: abc"] {
    check(SyncSecret.inside(c), "a password is seen in: \(c)")
}
for c in ["ls -la", "tail -f /var/log/x", "ssh -p 2222 me@web.example", "docker ps --format '{{.Names}}'", "docker run -p 80:80 -u 501:20 web", "git log --oneline", "mkdir -p a/b", "npm test", "cp -p a b", "lsof -i :4400", "mysql -u root -p shop",
          "psql -h db -p 5432", "export PGPASSWORD=$DB_PASS", "curl -u \"$ME:$PASS\" https://x.example", "kubectl get secrets", "passwd", "cat ~/.ssh/id_ed25519.pub", "echo hi | grep h", "curl http://localhost:4400/api", "git push -u origin main:main", "ssh-keygen -t ed25519", "brew upgrade", "gh auth token"] {
    check(!SyncSecret.inside(c), "no password in: \(c)")
}

// By kind, each in several ways of writing it.
for c in ["docker login -u x --password-stdin <<< abc123", "gh auth login --with-token <<< 'abc123'", "printf '%s' abc123 | docker login --password-stdin", "echo me:abc123 | chpasswd", "cryptsetup open /dev/sda1 x <<< abc",
          "ssh-keygen -N 'abc123' -f k", "ssh-keygen -p -P abc -N def -f k", "mosquitto_pub -u me -P abc123 -t a", "mosquitto_sub -P 'abc' -t a", "psexec \\\\h -u me -p abc cmd", "cypher-shell -u neo4j -p abc", "sometool --user me -P abc",
          "curl 'https://x.example/a?key=abc123def'", "curl 'https://x.example/a?a=1&sig=abc'", "open 'https://x.example/?session_id=abc'", "curl https://x.example/hooks/T0/abcdefgh12", "git clone https://abcdefghij0123456789@git.example/a",
          "curl -b 'session=abc123def456' https://x.example", "curl -sb sid=abc https://x.example", "curl --cookie \"a=b; sid=abc\" https://x.example", "curl -H 'Cookie: sid=abc123def' https://x.example", "wget --header='Cookie: sid=abc' https://x.example", "curl -H 'X-Session: abc' https://x.example",
          "expect -c 'send \"abc123\\r\"'", "expect -c \"spawn ssh a@b; expect assword; send \\\"abc\\r\\\"\"", "osascript -e 'tell app \"System Events\" to keystroke \"abc\"'",
          "net use z: \\\\h\\s abc123 /user:me", "net use \\\\h\\s /user:me abc123", "net user me abc123", "networksetup -setairportnetwork en0 \"My Net\" abc123", "sqlplus me/abc@db",
          "PIN=4821 ./unlock", "./unlock --pin 4821", "MK=abc ./x", "SIGNING_KEY=abc ./x", "MAT_KHAU=abc ./x",
          "ssh root@h # mk: abc123", "ssh root@h # pass abc123", "ssh root@h # mật khẩu là abc", "ssh root@h # mật khẩu abc".decomposedStringWithCanonicalMapping, "ssh root@h #pw=abc", "ssh root@h # user me, password abc", "ssh root@h # pin 4821", "ssh root@h # Mat khau abc",
          "aws configure set aws_secret_access_key abc123", "npm config set //reg.example/:_authToken abc", "redis-cli config set requirepass abc", "redis-cli auth abc", "git config user.password abc", "gh secret set NAME --body abc", "kubectl create secret generic x --from-literal=a=b", "nmcli dev wifi connect home password abc"] {
    check(SyncSecret.inside(c), "a password is seen in: \(c)")
}
for c in ["df -h", "mysql -u root -p", "ssh -p 2222 a@b", "scp -P 2222 f a@b:", "kubectl get secrets", "cp -p a b", "docker run -u 1000:1000 x", "docker run -u me -p 127.0.0.1:80:80 web", "rsync -avP a b", "grep -P 'a+' f", "grep -r password src", "ssh-keygen -N '' -f k", "ssh-keygen -p -f k",
          "curl -b cookies.txt https://x.example", "curl 'https://x.example/?page=2&id=5'", "wc -l <<< abc", "jq . <<< '{}'", "ssh root@h # main web server", "ssh root@h # máy chủ web", "gh secret list", "aws configure set region us-east-1", "git config credential.helper osxkeychain",
          "net use", "net user", "sort -k 2 f", "psql -U me -h db -p 5432 shop", "docker login -u me", "docker login --password-stdin <<< \"$PASS\"", "echo $TOKEN | gh auth login --with-token", "SSH_KEY=~/.ssh/id ./x", "ssh -i ~/.ssh/key a@b", "make pin-deps", "tar -xzf a.tgz", "git commit -m 'Fix login'"] {
    check(!SyncSecret.inside(c), "no password in: \(c)")
}
// A name and a password before the @ without a scheme, and Java's tools, whose options are one word.
for c in ["smbutil view //u:abc123@h", "smbutil view '//u:abc@h'", "mount_smbfs //me:ab/c@nas/share /tmp/x", "mount_smbfs \"//WORK;me:abc@nas/share\" m", "mount -t smbfs //me:abc@nas/s m", "open smb://me:abc@nas", "sometool me:abc@h.example", "sometool --url=me:abc@h",
          "keytool -storepass abc123 -list", "keytool -list -keystore k.jks -storepass 'abc'", "keytool -genkey -keypass abc", "keytool -importkeystore -srcstorepass abc -deststorepass def", "keytool -storepasswd -new abc", "jarsigner -storepass abc a.jar me", "java -Dkeypass=abc -jar a.jar",
          "java -Djavax.net.ssl.keyStorePassword=abc -jar a.jar", "STOREPASS=abc ./gradlew build", "apksigner sign --ks-pass pass:abc a.apk", "sometool --userpass abc", "sometool -rootpw abc"] {
    check(SyncSecret.inside(c), "a password is seen in: \(c)")
}
for c in ["smbutil view //u@h", "smbutil view -g //h", "mount_smbfs //me@nas/share m", "mount_smbfs \"//me:$PW@nas/share\" m", "keytool -list -keystore k.jks", "keytool -list -storepass \"$SP\"", "keytool -list -storepass:env SP", "keytool -list -storepass:file p.txt", "jarsigner -verify a.jar",
          "docker pull web:1.2@sha256:abcdef", "rsync -a x me@h:/srv", "scp f me@h:", "git clone git@git.example:a/b.git", "npm i x@npm:y@1.2", "ssh -J a@b:22,c@d e@f", "ssh -L 8080:localhost:80 me@h", "curl http://localhost:4400/a@b", "sometool --bypass cache", "compass=north ./x", "OLDPWD=/tmp ls"] {
    check(!SyncSecret.inside(c), "no password in: \(c)")
}
for w in ["web mk abc123", "mk: abc", "pass hunter", "mật khẩu: abc", "mật khẩu là abc", "password wifi abc123", "Shop (pw abc)", "PIN 4821", "me:abc@web.example", "me/abc123"] { check(SyncSecret.inWords(w), "a password is seen in the words: \(w)") }
for w in ["Shop", "Reset a password", "Đổi mật khẩu", "Web 01", "web.example", "10.0.0.5", "deploy", "ubuntu", "Máy chủ chính, chạy từ 2024", "Passport service", "Database / backup", "fe80::1"] { check(!SyncSecret.inWords(w), "no password in the words: \(w)") }

for w in ["Use the account me, password abc123x.", "The password is hunter", "mật khẩu: abc", "see https://me:abc@x.example"] { check(SyncSecret.inProse(w), "a password is seen in the prose: \(w)") }
for w in ["If you come across a password, key or token, give its place and kind, never its value.", "- Sign-in: sessions, password reset, codes that can be guessed or reused.", "- Secrets: in code, logs, URLs, error messages.", "Gặp mật khẩu, khoá hay token thì chỉ ghi vị trí và loại."] { check(!SyncSecret.inProse(w), "no password in the prose: \(w)") }
check(SyncSecret.numberless("docker run -u 1000:1000 x") == "docker run  x" && SyncSecret.numberless("curl -u me:abc x") == "curl -u me:abc x", "a user and group by number")

// MARK: What comes over the wire
check(SyncPack.read(d("{}")) == nil && SyncPack.read(Data(count: SyncPack.most + 1)) == nil, "not a pack")
check(SyncPack.read(SyncPack(version: 2).data()) == nil, "a pack of another kind")
check(SyncPack.read(SyncPack(items: ["command.1": SyncItem(v: Data(count: SyncPack.longest + 1), s: .init(at: 1, by: "b"))]).data()) == nil, "an item too long")
check(SyncPack.read(SyncPack(items: ["command.1": SyncItem(v: nil, s: .init(at: -1, by: "b"))]).data()) == nil, "a time that is none")
do {
    let (a, _) = two(["look.theme": d("x")], [:])
    check((try? JSONDecoder().decode(SyncBook.self, from: JSONEncoder().encode(a.book))) == a.book, "the book can be kept")
}

print(failed == 0 ? "sync: \(passed) checks passed" : "sync: \(failed) FAILED")
exit(failed == 0 ? 0 : 1)
