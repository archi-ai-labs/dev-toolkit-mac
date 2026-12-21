import CryptoKit
import Foundation

// Buddy to buddy (Buddy/ShareWire.swift, ShareTalk.swift): both sides over an in-memory pipe, and what an attacker
// on the network could try. No network, files only in a temp folder.

var failed = 0, passed = 0
func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { failed += 1; print("FAIL \(what)") } }

final class Pipe: @unchecked Sendable {
    private let lock = NSLock()
    private var buf = Data(), closed = false
    private var waiting: (n: Int, c: CheckedContinuation<Data, Error>)?
    func put(_ d: Data) {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { return }
        buf += d; deliver()
    }
    private func deliver() {
        guard let w = waiting else { return }
        if buf.count >= w.n { let out = Data(buf.prefix(w.n)); buf = Data(buf.dropFirst(w.n)); waiting = nil; w.c.resume(returning: out) }
        else if closed { waiting = nil; w.c.resume(throwing: ShareError.closed) }
    }
    func take(_ n: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { c in
            lock.lock(); defer { lock.unlock() }
            waiting = (n, c); deliver()
        }
    }
    func close() { lock.lock(); defer { lock.unlock() }; closed = true; deliver() }
}
final class End: ShareLine, @unchecked Sendable {
    let inn: Pipe, out: Pipe
    init(_ i: Pipe, _ o: Pipe) { inn = i; out = o }
    func send(_ d: Data) async throws { out.put(d) }
    func read(_ n: Int) async throws -> Data { try await inn.take(n) }
    func close() { inn.close(); out.close() }
}
func duplex() -> (End, End) { let a = Pipe(), b = Pipe(); return (End(a, b), End(b, a)) }

/// Someone in the middle who passes frames on and may change them.
func relay(_ from: End, _ to: End, _ change: @escaping @Sendable (Data) -> Data) -> Task<Void, Never> {
    Task {
        while let n = try? await from.read(4), let body = try? await from.read(ShareWire.length(n)) {
            try? await to.send(ShareWire.frame(change(body)))
        }
        to.close()
    }
}

let alice = ShareMe(key: .init(), name: "Alice Mac")
let bob = ShareMe(key: .init(), name: "Bob Mac")
let key = SymmetricKey(size: .bits256)

/// Alice greets Bob; `mitm` may change what Alice sends, `back` what Bob sends.
func hello(expect: String? = bob.id, mitm: (@Sendable (Data) -> Data)? = nil, back: (@Sendable (Data) -> Data)? = nil)
    async -> (ShareChannel?, SharePeer?, ShareChannel?, SharePeer?, Error?, Error?) {
    let (a, b): (End, End)
    if mitm != nil || back != nil {
        let (a1, m1) = duplex(), (m2, b2) = duplex()
        _ = relay(m1, m2, mitm ?? { $0 }); _ = relay(m2, m1, back ?? { $0 })
        a = a1; b = b2
    } else { (a, b) = duplex() }
    async let c: (ShareChannel?, SharePeer?, Error?) = {
        do { let r = try await ShareTalk.helloAsClient(a, me: alice, expect: expect); return (r.0, r.1, nil) } catch { a.close(); return (nil, nil, error) }
    }()
    async let s: (ShareChannel?, SharePeer?, Error?) = {
        do { let first = try await ShareTalk.hear(b); let r = try await ShareTalk.helloAsServer(b, first: first, me: bob); return (r.0, r.1, nil) }
        catch { b.close(); return (nil, nil, error) }
    }()
    let (cc, cp, ce) = await c, (sc, sp, se) = await s
    return (cc, cp, sc, sp, ce, se)
}

// MARK: The greeting

do {
    let (c, cp, s, sp, _, _) = await hello()
    check(c != nil && s != nil, "two buddies greet each other")
    check(cp?.id == bob.id && sp?.id == alice.id && sp?.name == "Alice Mac", "each side learns the other's id from its key")
    check(alice.id.count == 20 && alice.id != bob.id && ShareTalk.validID(alice.id) != nil, "ids are 20 hex digits, one per key")
    if let c, let s {
        try await c.say(ShareMsg(t: "ping"))
        check((try? await s.hear("ping")) != nil, "sealed words arrive")
    }
}
do {
    let (c, _, _, _, ce, _) = await hello(expect: "cccccccccccccccccccc")
    check(c == nil && ce as? ShareError == .refused, "the sender checks that it reached the Mac it saw when looking")
}
do {
    // Someone in the middle puts his own keys in Alice's greeting: Bob signs what he saw, Alice refuses it.
    let mallory = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
    let (c, _, s, _, _, _) = await hello(mitm: { d in
        guard var m = ShareMsg.read(d), m.t == "hi" else { return d }
        m.k = mallory; return m.data()
    })
    check(c == nil && s == nil, "a key swapped in the middle stops both sides")
}
do {
    let (c, _, s, _, _, _) = await hello(back: { d in
        guard var m = ShareMsg.read(d), m.t == "hi" else { return d }
        m.name = "Your Bank"; return m.data()
    })
    check(c == nil && s == nil, "a name changed on the way breaks the signature")
}
do {
    // A Mac that pretends to be Bob by name, with another key: it gets another id, so it is a stranger.
    let fake = ShareMe(key: .init(), name: "Bob Mac")
    check(fake.id != bob.id, "copying a name does not copy the id")
    let (c, _, s, _, ce, _) = await hello(back: { d in
        guard var m = ShareMsg.read(d), m.t == "hi" else { return d }
        m.p = fake.key.publicKey.rawRepresentation.base64EncodedString(); return m.data()
    })
    check(c == nil && s == nil && ce as? ShareError == .refused, "another key answering for Bob is refused")
}
do {
    let (c, _, s, _, _, _) = await hello(mitm: { d in
        guard var m = ShareMsg.read(d), m.t == "auth" else { return d }
        m.sig = Data(count: 64).base64EncodedString(); return m.data()
    })
    check(c != nil && s == nil, "the receiving side checks the sender's signature too")
}

// MARK: Sealed frames

do {
    let nc = ShareHello.nonce(), ns = ShareHello.nonce()
    var a = ShareSession(key: key, client: nc, server: ns, isClient: true), b = ShareSession(key: key, client: nc, server: ns, isClient: false)
    let one = try a.seal(.msg, Data("one".utf8)), two = try a.seal(.msg, Data("two".utf8))
    check((try? b.open(two)) == nil, "a frame out of order does not open")
    var b2 = ShareSession(key: key, client: nc, server: ns, isClient: false)
    check((try? b2.open(one))?.1 == Data("one".utf8), "frames open in order")
    check((try? b2.open(one)) == nil, "a replayed frame does not open")
    var flipped = two; flipped[0] ^= 1
    var b3 = ShareSession(key: key, client: nc, server: ns, isClient: false); _ = try? b3.open(one)
    check((try? b3.open(flipped)) == nil, "a changed byte does not open")
    var a2 = ShareSession(key: key, client: nc, server: ns, isClient: true)
    check((try? a2.open(one)) == nil, "a frame cannot be bounced back to its sender")
    var other = ShareSession(key: key, client: ShareHello.nonce(), server: ns, isClient: false)
    check((try? other.open(one)) == nil, "a frame from another connection does not open")
    check((try? a.seal(.data, Data(count: ShareWire.chunk + 1))) == nil, "a piece larger than a chunk is not sealed")
}
do {
    let (a, b) = duplex()
    try await a.send(ShareWire.frame(Data(count: ShareWire.plainMax + 1)))
    do { _ = try await ShareTalk.hear(b); check(false, "big plain frame") } catch { check(error as? ShareError == .tooBig, "a big frame before the key is refused unread") }
    let (a2, b2) = duplex()
    try await a2.send(Data([0xff, 0xff, 0xff, 0xff]))
    do { _ = try await ShareTalk.frame(b2, max: ShareWire.sealedMax); check(false, "4 GB frame") } catch { check(error as? ShareError == .tooBig, "a 4 GB length is refused") }
    let (a3, b3) = duplex()
    try await a3.send(ShareWire.frame(Data("{\"t\":\"hi\",\"id\":\"../../etc\"}".utf8)))
    let m = try await ShareTalk.hear(b3)
    check(ShareTalk.validID(m.id) == nil, "an id with odd characters is not taken")
}

// MARK: Sending a file

let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share-tests-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let source = dir.appendingPathComponent("source.bin")
let content = Data((0..<(ShareWire.chunk * 2 + 1234)).map { UInt8($0 % 251) })
try content.write(to: source)
let inboxDir = dir.appendingPathComponent("inbox")
try FileManager.default.createDirectory(at: inboxDir, withIntermediateDirectories: true)

final class Box<T>: @unchecked Sendable { var v: T; init(_ v: T) { self.v = v } }
func inbox(yes: Bool, room: Int64? = nil, asked: Box<ShareTalk.Offer?>) -> ShareTalk.Inbox {
    ShareTalk.Inbox(room: { room }, decide: { o, _ in asked.v = o; return yes },
                    start: { let u = inboxDir.appendingPathComponent(".part-\(UUID().uuidString)"); FileManager.default.createFile(atPath: u.path, contents: nil); return u },
                    keep: { part, name in
                        let free = ShareName.free(name) { FileManager.default.fileExists(atPath: inboxDir.appendingPathComponent($0).path) }
                        let to = inboxDir.appendingPathComponent(free); try FileManager.default.moveItem(at: part, to: to); return to })
}
func transfer(name: String, yes: Bool = true, room: Int64? = nil, size: Int64? = nil, sabotage: Bool = false) async -> (Result<String, Error>, Result<URL?, Error>, ShareTalk.Offer?) {
    let (c, _, s, _, _, _) = await hello()
    guard let c, let s else { return (.failure(ShareError.closed), .failure(ShareError.closed), nil) }
    let asked = Box<ShareTalk.Offer?>(nil)
    let offer = ShareTalk.Offer(file: name, size: size ?? Int64(content.count), folder: false, secs: 3, rate: 1e6, route: "LAN")
    async let sent: Result<String, Error> = {
        do {
            _ = try await ShareTalk.measure(c)
            if sabotage {
                // A paired Mac that lies: says one size, then sends more than it said.
                try await c.say(ShareMsg(t: "offer", file: name, size: 10))
                _ = try await c.hear("yes")
                try await c.push(.data, Data(count: 11))
                _ = try await c.hear()
                return .success("")
            }
            return .success(try await ShareTalk.send(c, url: source, offer: offer, progress: { _ in }))
        } catch { c.line.close(); return .failure(error) }
    }()
    async let got: Result<URL?, Error> = { do { return .success(try await ShareTalk.receive(s, from: SharePeer(id: alice.id, name: "Alice Mac"), inbox: inbox(yes: yes, room: room, asked: asked))) } catch { s.line.close(); return .failure(error) } }()
    let (a, b) = await (sent, got)
    return (a, b, asked.v)
}
do {
    let (sent, got, asked) = await transfer(name: "report.pdf")
    if case .success(let name) = sent, case .success(let url?) = got {
        check(name == "report.pdf" && (try? Data(contentsOf: url)) == content, "the file arrives whole")
        check(asked?.size == Int64(content.count) && asked?.secs == 3, "the person is told the size and the time before saying yes")
    } else { check(false, "send a file: \(sent) \(got)") }
    let (sent2, got2, _) = await transfer(name: "report.pdf")
    if case .success(let name) = sent2, case .success(let url?) = got2 { check(name == "report 2.pdf" && url.lastPathComponent == "report 2.pdf", "a second file of the same name does not overwrite the first") }
    else { check(false, "second file") }
}
do {
    let (_, got, asked) = await transfer(name: "../../Library/LaunchAgents/evil\u{202E}fdp.app")
    if case .success(let url?) = got {
        check(url.deletingLastPathComponent().standardizedFileURL == inboxDir.standardizedFileURL, "a name with folders stays in the inbox")
        check(!url.lastPathComponent.unicodeScalars.contains("\u{202E}") && asked?.file == "Library-LaunchAgents-evilfdp.app", "a right-to-left mark is taken out of the name: \(asked?.file ?? "")")
    } else { check(false, "odd name: \(got)") }
}
do {
    let (sent, got, _) = await transfer(name: "no.txt", yes: false)
    if case .failure(let e) = sent, case .success(nil) = got { check(e as? ShareError == .declined("no"), "saying no stops the sender") } else { check(false, "decline: \(sent) \(got)") }
    let (sent2, _, asked) = await transfer(name: "big.iso", room: 500)
    if case .failure(let e) = sent2 { check(e as? ShareError == .declined("space") && asked == nil, "no room: refused without asking") } else { check(false, "no room") }
    let (_, got3, _) = await transfer(name: "lie.bin", sabotage: true)
    if case .failure = got3 { check(true, "more bytes than offered end the transfer") } else { check(false, "oversend: \(got3)") }
    let left = (try? FileManager.default.contentsOfDirectory(atPath: inboxDir.path)) ?? []
    check(!left.contains { $0.hasPrefix(".part") }, "nothing half-written is left behind: \(left)")
}

// MARK: Messages

func chat(_ text: String, take: ShareTalk.Heard = .taken, raw: Bool = false, id: String? = nil, shown: Box<Bool?> = Box(nil), gotID: Box<String?> = Box(nil)) async -> (Error?, Result<URL?, Error>, String?) {
    let (c, _, s, _, _, _) = await hello()
    guard let c, let s else { return (ShareError.closed, .failure(ShareError.closed), nil) }
    let heard = Box<String?>(nil)
    let box = { var b = inbox(yes: false, asked: Box(nil)); b.message = { t, i, p in heard.v = p.id == alice.id ? t : "wrong peer"; gotID.v = i; return take }; return b }()
    async let sent: Error? = {
        do {
            if raw { try await c.say(ShareMsg(t: "say", id: id, text: text)); let a = try await c.hear(); return a.t == "ok" ? nil : ShareError.declined(a.why ?? "") }
            shown.v = try await ShareTalk.tell(c, text, id: id); return nil
        } catch { c.line.close(); return error }
    }()
    async let got: Result<URL?, Error> = { do { return .success(try await ShareTalk.receive(s, from: SharePeer(id: alice.id, name: "Alice Mac"), inbox: box)) } catch { s.line.close(); return .failure(error) } }()
    let (a, b) = await (sent, got)
    return (a, b, heard.v)
}
do {
    let (e, got, heard) = await chat("chào Bob 👋🏽, gửi file nhé")
    if case .success(nil) = got { check(e == nil && heard == "chào Bob 👋🏽, gửi file nhé", "a message arrives sealed, emoji whole: \(String(describing: heard))") } else { check(false, "message: \(got)") }
    let id = UUID().uuidString, shown = Box<Bool?>(nil), gotID = Box<String?>(nil)
    _ = await chat("có id", id: id, shown: shown, gotID: gotID)
    check(gotID.v == id && shown.v == true, "a message carries its id, so it is kept once and can be reacted to")
    _ = await chat("id giả", raw: true, id: "../../x", gotID: gotID)
    check(gotID.v == nil, "a forged message id is dropped")
    let waited = Box<Bool?>(nil)
    let (ew, _, _) = await chat("chờ nhé", take: .waiting, shown: waited)
    check(ew == nil && waited.v == false, "a message held for the person's yes tells the sender it waits")
    let (e2, _, heard2) = await chat("không", take: .refused)
    check(e2 as? ShareError == .declined("no") && heard2 == "không", "a message turned down tells the sender no")
    let (e3, got3, heard3) = await chat("\u{202E}\u{200B}\u{0007}  ", raw: true)
    if case .failure = got3 { check(heard3 == nil && e3 != nil, "a message of only hidden characters is never shown") } else { check(false, "empty message: \(got3)") }
    let (_, _, heard4) = await chat(String(repeating: "ă", count: 2500) + "end", raw: true)
    check((heard4?.utf8.count ?? 0) <= ShareWire.textMax && heard4?.hasSuffix("end") == false, "a long message is cut to \(ShareWire.textMax) bytes")
    let (e5, got5, heard5) = await chat(String(repeating: "x", count: 20_000), raw: true)
    if case .failure = got5 { check(heard5 == nil && e5 != nil, "a message larger than a frame ends the connection unread") } else { check(false, "huge message: \(got5)") }
}
// Reactions: only the six, only on a real message id.
func reactOnce(_ ref: String, _ e: String, raw: Bool = false) async -> (Error?, (String, String)?) {
    let (c, _, s, _, _, _) = await hello()
    guard let c, let s else { return (ShareError.closed, nil) }
    let got = Box<(String, String)?>(nil)
    let box = { var b = inbox(yes: false, asked: Box(nil)); b.react = { r, e, _ in got.v = (r, e); return true }; return b }()
    async let sent: Error? = {
        do {
            if raw { try await c.say(ShareMsg(t: "react", id: ref, text: e)); let a = try await c.hear(); return a.t == "ok" ? nil : ShareError.declined(a.why ?? "") }
            try await ShareTalk.react(c, to: ref, e); return nil
        } catch { c.line.close(); return error }
    }()
    async let r: Void = { _ = try? await ShareTalk.receive(s, from: SharePeer(id: alice.id, name: "Alice Mac"), inbox: box); s.line.close() }()
    let (a, _) = await (sent, r)
    return (a, got.v)
}
do {
    let ref = UUID().uuidString
    let (e1, g1) = await reactOnce(ref, "❤️")
    check(e1 == nil && g1?.0 == ref && g1?.1 == "❤️", "a reaction arrives for its message")
    let (_, g2) = await reactOnce(ref, "💩", raw: true)
    check(g2 == nil, "a reaction outside the six is never taken")
    let (_, g3) = await reactOnce("not-an-id", "👍", raw: true)
    check(g3 == nil, "a reaction to a forged id is never taken")
    let (e4, g4) = await reactOnce(ref, "")
    check(e4 == nil && g4?.1 == "", "a reaction can be taken back")
}
check(ShareText.onlyEmoji("👍") && ShareText.onlyEmoji("❤️ 😂") && ShareText.onlyEmoji("👨‍👩‍👧") && !ShareText.onlyEmoji("ok 👍") && !ShareText.onlyEmoji("123") && !ShareText.onlyEmoji("😀😀😀😀"),
      "emoji alone (three at most) are told apart from words")
check(ShareText.clean("a\u{202E}gpj.exe") == "agpj.exe", "a right-to-left mark is taken out of a message")
check(ShareText.clean("line1\r\nline2\n\n\n\n\n\nline3\tx") == "line1\nline2\n\n\nline3\tx", "line breaks kept, at most three in a row, tabs kept")
check(ShareText.clean("👨‍👩‍👧 ❤️") == "👨‍👩‍👧 ❤️", "joined emoji stay whole")
do {
    var log = ShareChatLog()
    let bob = SharePeer(id: "0123456789abcdef0123", name: "Bob Mac", trust: .mine, route: "Tailscale", host: "100.64.0.2", device: "bobs-mac")
    let now = Date()
    log.add(ShareNote(mine: false, at: now.addingTimeInterval(-8 * 86_400), text: "old", state: .received), with: bob, unread: true)
    log.add(ShareNote(mine: false, at: now, text: "new", state: .received), with: bob, unread: true)
    log.add(ShareNote(mine: true, at: now, text: "hi", state: .sent), with: SharePeer(id: "ffffffffffffffffffff", name: "Eve", host: "192.168.1.9"))
    check(log.threads.count == 2 && log.unread == 2, "one conversation per Mac, unread counted")
    var renamed = bob; renamed.name = "Totally Bob"
    log.meet(renamed)
    check(log.thread(bob.id)?.shown == "bobs-mac" && log.threads.count == 2, "a new name does not make a new conversation; your Mac keeps its Tailscale name")
    log.prune(now: now)
    check(log.thread(bob.id)?.notes.map(\.text) == ["new"] && log.unread == 1, "messages older than seven days are gone")
    log.prune(now: now.addingTimeInterval(8 * 86_400))
    check(log.threads.isEmpty, "a conversation with nothing left goes")
    log.add(ShareNote(mine: true, at: now, text: "x", state: .sent), with: bob)
    let file = dir.appendingPathComponent("messages.json")
    try? log.save(file)
    let perms = (try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int) ?? 0
    check(ShareChatLog.load(file) == log && perms == 0o600, "kept on disk, readable by this user only")
    try? Data("{\"threads\":[{\"id\":\"../../evil\",\"name\":\"x\",\"notes\":[]}],\"allowed\":{}}".utf8).write(to: file)
    check(ShareChatLog.load(file).threads.isEmpty, "a conversation with a forged id is dropped on load")
    // A new LAN Mac's messages wait apart until you answer.
    var held = ShareChatLog()
    let eve = SharePeer(id: "eeeeeeeeeeeeeeeeeeee", name: "Eve", host: "192.168.1.9")
    let first = ShareNote(mine: false, at: now, text: "hi", state: .received)
    check(held.hold(first, from: eve) && held.threads.isEmpty && held.requests.count == 1, "held messages are not a conversation yet")
    check(held.has(first.id, in: eve.id), "a held message sent twice is kept once")
    for i in 0..<30 { _ = held.hold(ShareNote(mine: false, at: now, text: "\(i)", state: .received), from: eve) }
    check(held.requests[0].notes.count == ShareChatLog.mostHeld, "at most \(ShareChatLog.mostHeld) messages wait from one Mac")
    for i in 0..<15 { _ = held.hold(ShareNote(mine: false, at: now, text: "x", state: .received), from: SharePeer(id: String(format: "%020d", i), name: "M\(i)")) }
    check(held.requests.count == ShareChatLog.mostRequests, "at most \(ShareChatLog.mostRequests) Macs wait")
    held.admit(eve.id)
    check(held.thread(eve.id)?.notes.count == ShareChatLog.mostHeld && held.allowed[eve.id] == "Eve" && held.thread(eve.id)?.unread == ShareChatLog.mostHeld, "let in: what it said shows, unread")
    held.drop(String(format: "%020d", 0))
    check(held.requests.count == ShareChatLog.mostRequests - 2, "told no: its messages go")
    let mineNote = ShareNote(mine: true, at: now, text: "yo", state: .queued)
    held.add(mineNote, with: eve)
    check(held.queued.map(\.note.id) == [mineNote.id], "a message that could not go waits in the queue")
    check(held.react(mineNote.id, in: eve.id, "👍") && held.thread(eve.id)?.notes.last?.react == "👍" && !held.react(UUID(), in: eve.id, "👍"), "a reaction lands on its message only")
    let file2 = dir.appendingPathComponent("held.json")
    try? held.save(file2)
    check(ShareChatLog.load(file2) == held, "requests and reactions are kept on disk")
    try? Data("{\"threads\":[],\"allowed\":{}}".utf8).write(to: file2)
    check(ShareChatLog.load(file2).requests.isEmpty, "a history from before requests still loads")
    // The buddy's data over time.
    var h = BuddyStorage.History()
    let day = 86_400.0, t0 = Date(timeIntervalSince1970: 1_800_000_000)
    for i in 0..<40 { h.note(Int64(i) * 1_000_000, on: t0.addingTimeInterval(Double(i) * day)) }
    check(h.days.count == BuddyStorage.History.keep, "one number a day, 30 days kept")
    check(h.week(now: t0.addingTimeInterval(39 * day)) == 7_000_000, "growth over a week")
    check(BuddyStorage.worrying(total: 2 << 30, week: 0) && BuddyStorage.worrying(total: 1, week: 300 << 20) && !BuddyStorage.worrying(total: 500 << 20, week: 10 << 20), "warned only when big or growing fast")
    var g = ShareChatGate()
    var taken = 0
    for i in 0..<40 where g.take("a", now: Double(i) * 0.1) { taken += 1 }
    check(taken == ShareChatGate.perMinute && g.take("b", now: 4) && g.take("a", now: 70), "at most 30 messages a minute from one Mac")
    g.refuse("a", now: 100)
    check(g.shut("a", now: 200) && !g.shut("a", now: 701) && !g.shut("b", now: 200), "told no: not asked again for ten minutes")
}

// MARK: Names, addresses, time

check(ShareName.clean(".hidden") == "hidden" && ShareName.clean("  ") == "file" && ShareName.clean("a\u{0}b\u{200B}c") == "abc", "hidden, empty and invisible characters")
check(ShareName.clean("x:y/z\\w") == "x-y-z-w", "no folder separators")
let long = ShareName.clean(String(repeating: "ả", count: 300) + ".tar.gz")
check(long.utf8.count <= ShareName.maxBytes && long.hasSuffix(".gz"), "a long name is cut and keeps its extension")
check(ShareName.free("a.pdf") { ["a.pdf", "a 2.pdf"].contains($0) } == "a 3.pdf" && ShareName.free("Makefile") { $0 == "Makefile" } == "Makefile 2", "free names")
check(ShareAddr.usable(["100.64.0.1", "100.128.0.1", "10.0.0.2", "172.16.4.4", "172.32.0.1", "192.168.0.1", "1.1.1.1", "evil.com", "192.168.0.256"]) == ["100.64.0.1", "10.0.0.2", "172.16.4.4", "192.168.0.1"],
      "only LAN and Tailscale addresses are kept")
check(ShareAddr.usable(Array(repeating: "10.0.0.1", count: 50)).count == 8, "at most 8 addresses")
check(ShareAddr.lan("127.0.0.1") == false && ShareAddr.loopback("127.0.0.1") && !ShareAddr.loopback("127.0.0.1.5"), "loopback is told apart")
var gate = ShareGate()
for i in 0..<4 { gate.failed("1.2.3.4", now: Double(i)) }
check(!gate.blocked("1.2.3.4", now: 5), "four failures are forgiven")
gate.failed("1.2.3.4", now: 5)
check(gate.blocked("1.2.3.4", now: 6) && !gate.blocked("1.2.3.5", now: 6) && !gate.blocked("1.2.3.4", now: 700), "five failures block that address for ten minutes")
check(ShareETA.rate(bytes: 1_000_000, seconds: 1.1, rtt: 0.1) == 1_000_000, "rate takes off the round trip")
check(abs(ShareETA.seconds(size: 100_000_000, rate: 10_000_000, rtt: 0.05) - 10.1) < 0.001, "100 MB at 10 MB/s")
check(ShareETA.words(1) == L("under 2 seconds", "dưới 2 giây") && ShareETA.words(45) == L("about 45 seconds", "khoảng 45 giây") && ShareETA.words(7200 + 600) == L("about 2 h 10 min", "khoảng 2 giờ 10 phút"),
      "time in words")

print(failed == 0 ? "OK — \(passed) share checks passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
