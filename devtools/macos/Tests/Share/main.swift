import AVFoundation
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
    let (sent4, _, asked4) = await transfer(name: "huge.iso", room: 5_000_000_000, size: .max)
    if case .failure(let e) = sent4 { check(e as? ShareError == .declined("space") && asked4 == nil, "the largest size a number holds is refused as no room, without a crash") } else { check(false, "largest size") }
    let (_, got3, _) = await transfer(name: "lie.bin", sabotage: true)
    if case .failure = got3 { check(true, "more bytes than offered end the transfer") } else { check(false, "oversend: \(got3)") }
    let left = (try? FileManager.default.contentsOfDirectory(atPath: inboxDir.path)) ?? []
    check(!left.contains { $0.hasPrefix(".part") }, "nothing half-written is left behind: \(left)")
}

// Numbers an offer can carry that do not fit an Int: shown as something, never a crash.
for v in [1e19, 1e308, .infinity, -.infinity, .nan, -1e308] as [Double] { check(!ShareETA.words(v).isEmpty && !ShareETA.speed(v).isEmpty, "a time or speed of \(v) is shown without a crash") }
check(ShareETA.words(3725) == "about 1 h 2 min" || ShareETA.words(3725) == "khoảng 1 giờ 2 phút", "an ordinary time reads as before")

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

// MARK: Pings and calls

/// Alice pings Bob; Bob's side answers with `take`, or speaks like an older Dev Buddy.
func ping(_ take: Nudged, old: Bool = false) async -> (Result<(rtt: Double, quiet: Bool), Error>, Int) {
    let (c, _, s, _, _, _) = await hello()
    guard let c, let s else { return (.failure(ShareError.closed), 0) }
    let shown = Box(0)
    let box = { var b = inbox(yes: false, asked: Box(nil)); b.nudge = { p in shown.v += p.id == alice.id ? 1 : 100; return take }; return b }()
    async let r: Void = {
        if old { _ = try? await s.hear("ping"); try? await s.say(ShareMsg(t: "pong")); if (try? await s.next()) != nil { shown.v += 1 } }
        else { _ = try? await ShareTalk.receive(s, from: SharePeer(id: alice.id, name: "Alice Mac"), inbox: box) }
        s.line.close()
    }()
    let out: Result<(rtt: Double, quiet: Bool), Error>
    do { out = .success(try await ShareTalk.nudge(c)) } catch { out = .failure(error) }
    c.line.close(); await r
    return (out, shown.v)
}
do {
    if case .success(let r) = await ping(.shown).0 { check(!r.quiet && r.rtt >= 0 && r.rtt < 2, "a ping arrives, with its round trip") } else { check(false, "ping") }
    if case .success(let r) = await ping(.quiet).0 { check(r.quiet, "a ping to someone busy says it left a mark") } else { check(false, "quiet ping") }
    if case .failure(let e) = await ping(.often).0 { check(e as? ShareError == .declined("often"), "a ping too soon is turned down") } else { check(false, "often") }
    if case .failure(let e) = await ping(.friend).0 { check(e as? ShareError == .declined("friend"), "a ping from someone who is not a friend is turned down") } else { check(false, "friend") }
    let (r, seen) = await ping(.shown, old: true)
    if case .failure(let e) = r { check(e as? ShareError == .old && seen == 0, "an older Dev Buddy is told apart, and nothing it does not know is sent") } else { check(false, "old") }
}

/// Both ends of a call over a pipe. `bob` acts for the one called, `alice` for the caller.
final class Phone: @unchecked Sendable {
    var call: ShareCall!, line: ShareLine
    let states = Box<[ShareCall.State]>([]), voice = Box<[[Int16]]>([]), muted = Box<Bool?>(nil)
    init(_ ch: ShareChannel, outgoing: Bool, _ t: ShareCall.Timing) {
        line = ch.line; call = ShareCall(ch, outgoing: outgoing, timing: t)
        call.onState = { [states] s in states.v.append(s) }
        call.onVoice = { [voice] s in voice.v.append(s) }
        call.onMuted = { [muted] on in muted.v = on }
    }
    func reaches(_ s: ShareCall.State) async { for _ in 0..<300 where !states.v.contains(s) { try? await Task.sleep(for: .milliseconds(10)) } }
}
let quick = ShareCall.Timing(beat: 0.05, silence: 0.6, ring: 30)
func phone(_ t: ShareCall.Timing = quick, refuse: String? = nil, old: Bool = false, act: @escaping @Sendable (Phone, Phone) async -> Void) async -> (CallEnd, CallEnd?, Phone?, Phone?) {
    let (c, _, s, _, _, _) = await hello()
    guard let c, let s else { return (.lost, nil, nil, nil) }
    let a = Phone(c, outgoing: true, t), b = Phone(s, outgoing: false, t), bobEnd = Box<CallEnd?>(nil)
    var box = inbox(yes: false, asked: Box(nil))
    box.call = { ch, _ in
        if let refuse { try? await ch.say(ShareMsg(t: "no", why: refuse)); return }
        bobEnd.v = await b.call.run()
    }
    let inb = box
    async let bobs: Void = {
        if old { _ = try? await s.hear("ping"); try? await s.say(ShareMsg(t: "pong")); _ = try? await s.next() }
        else { _ = try? await ShareTalk.receive(s, from: SharePeer(id: alice.id, name: "Alice Mac"), inbox: inb) }
        s.line.close()
    }()
    async let does: Void = act(a, b)
    let end = await a.call.run()
    _ = await (bobs, does)
    return (end, bobEnd.v, a, b)
}
let hum = (0..<CallSound.samples).map { Int16($0 * 50 - 8000) }
do {
    // Answered: voice both ways and in order, mute shown, then goodbye.
    let (e1, e2, a, b) = await phone { a, b in
        await a.reaches(.ringing)
        a.call.speak(hum); b.call.speak(hum)          // before the yes: never leaves
        try? await Task.sleep(for: .milliseconds(80))
        check(a.voice.v.isEmpty && b.voice.v.isEmpty && !b.states.v.contains(.talking), "no voice goes before the person called says yes, and nothing answers by itself")
        b.call.answer(true)
        await a.reaches(.talking)
        for i in 0..<40 { a.call.speak([Int16](repeating: Int16(i), count: CallSound.samples)); b.call.speak(hum); if i == 20 { a.call.mute(true) }; try? await Task.sleep(for: .milliseconds(4)) }
        try? await Task.sleep(for: .milliseconds(200))
        a.call.hangUp()
    }
    check(e1 == .hungUp && e2 == .theyHungUp, "hanging up ends both sides: \(e1) \(String(describing: e2))")
    let order = b?.voice.v.map { $0[0] } ?? []
    check(order.count > 30 && order == order.sorted() && a?.voice.v.last == hum, "voice arrives both ways, whole and in order: \(order.count) frames")
    check(b?.muted.v == true && a?.states.v == [.ringing, .talking], "a muted microphone shows on the other side")
}
do {
    let (e1, e2, _, _) = await phone { a, b in await a.reaches(.ringing); b.call.answer(false) }
    check(e1 == .declined && e2 == .declined, "saying no stops the caller")
    let (e3, e4, _, _) = await phone { a, _ in await a.reaches(.ringing); a.call.hangUp() }
    check(e3 == .hungUp && e4 == .cancelled, "the caller gives up: the other side stops ringing (a missed call): \(e3) \(String(describing: e4))")
    let (e5, e6, _, _) = await phone(.init(beat: 0.05, silence: 0.6, ring: 0.3)) { _, _ in }
    check(e5 == .noAnswer && e6 == .noAnswer, "nobody answers: both sides stop by themselves: \(e5) \(String(describing: e6))")
    for (why, want) in [("busy", CallEnd.busy), ("quiet", .quiet), ("friend", .notFriend), ("often", .often)] {
        let (e, _, _, _) = await phone(refuse: why) { _, _ in }
        check(e == want, "turned down before it rings, and told why: \(why)")
    }
    let began = Date()
    let (e7, _, _, _) = await phone(old: true) { _, _ in }
    check(e7 == .old && Date().timeIntervalSince(began) < 1, "calling an older Dev Buddy says so at once")
    let (e8, e9, _, _) = await phone { a, b in await a.reaches(.ringing); b.call.answer(true); await a.reaches(.talking); a.line.close() }
    check(e8 == .lost && e9 == .lost, "a connection cut in the middle ends both sides: \(e8) \(String(describing: e9))")
}
do {
    // The other Mac goes silent without closing (asleep, out of range).
    let (c, _, s, _, _, _) = await hello()
    if let c, let s {
        let a = Phone(c, outgoing: true, quick)
        async let far: Void = { _ = try? await s.hear("ping"); try? await s.say(ShareMsg(t: "pong", v: 2)); _ = try? await s.hear("call"); try? await s.say(ShareMsg(t: "ringing")); try? await s.say(ShareMsg(t: "yes")) }()
        let t = Date(), e = await a.call.run()
        await far
        check(e == .lost && Date().timeIntervalSince(t) < 3, "a Mac gone silent ends the call by itself")
    } else { check(false, "silent Mac") }
    // Voice before the yes breaks the rules: the one called hangs up and never plays it.
    let (c2, _, s2, _, _, _) = await hello()
    if let c2, let s2 {
        let b = Phone(s2, outgoing: false, quick)
        async let e = b.call.run()
        try? await c2.push(.voice, CallSound.pack(hum))
        let end = await e
        check(end == .lost && b.voice.v.isEmpty && !b.states.v.contains(.talking), "voice pushed before the yes is never played")
    } else { check(false, "early voice") }
}
check(CallSound.unpack(CallSound.pack(hum)) == hum && CallSound.pack(hum).count == 641, "a voice frame packs and unpacks")
check(CallSound.unpack(Data()) == nil && CallSound.unpack(Data(count: 641)) == nil && CallSound.unpack(CallSound.pack(hum) + Data([0])) == nil, "a frame of another size or format is not played")
check(CallSound.level([Int16](repeating: 0, count: 320)) == 0 && CallSound.level([Int16](repeating: 20_000, count: 320)) == 1, "the level bar runs from silent to loud")
// The microphone's own format (48 kHz, 3 channels; 44.1 kHz, 1 channel) becomes 16 kHz pieces with the same tone in them.
for (rate, channels) in [(48_000.0, 3), (44_100.0, 1), (16_000.0, 1)] {
    let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | UInt32(channels))!
    let f = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, interleaved: false, channelLayout: layout), b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 1024)!
    b.frameLength = 1024
    guard let mic = CallMic(from: f) else { check(false, "microphone at \(rate)"); continue }
    var all: [Int16] = [], n = 0, even = true
    while Double(n) < rate {
        for i in 0..<1024 { b.floatChannelData![0][i] = Float(0.5 * sin(2 * .pi * 500 * Double(n + i) / rate)); for c in 1..<max(channels, 2) where c < channels { b.floatChannelData![c][i] = 0 } }
        for p in mic.take(b) { even = even && p.count == CallSound.samples; all += p }
        n += 1024
    }
    let turns = zip(all, all.dropFirst()).filter { $0 < 0 && $1 >= 0 }.count, secs = Double(all.count) / CallSound.rate, top = Int(all.max() ?? 0)
    check(even && abs(secs - Double(n) / rate) < 0.06 && abs(Double(turns) / secs - 500) < 8 && abs(top - 16384) < 900, "\(Int(rate)) Hz × \(channels): \(secs) s, \(turns) turns, top \(top)")
}
do {
    let b = CallBuffer(); var out = [Float](repeating: 9, count: 320)
    b.put([Int16](repeating: 16384, count: 320)); b.take(&out, 320)
    check(out.allSatisfy { $0 == 0 } && b.waiting == 320, "playing waits for 60 ms, so it does not stutter")
    b.put([Int16](repeating: 16384, count: 640)); b.take(&out, 320)
    check(out.allSatisfy { $0 == 0.5 } && b.waiting == 640, "then it plays")
    b.take(&out, 320); b.take(&out, 320); b.take(&out, 320)
    check(out.allSatisfy { $0 == 0 }, "run dry, it plays silence")
    for i in 0..<100 { b.put([Int16](repeating: Int16(i), count: 320)) }
    check(b.waiting <= CallBuffer.most, "voice that piles up is cut to 300 ms at most")
    var last: Float = 0
    while b.waiting > 0 { b.take(&out, 1); last = out[0] }
    check(last == Float(99) / 32768, "and the newest is kept")
}
do {
    var g = CallGate()
    check(g.ping("a", now: 0) && !g.ping("a", now: 29) && g.ping("b", now: 1) && g.wait("a", now: 10) == 20 && g.ping("a", now: 30), "one ping every 30 seconds from each Mac")
    var rang = 0
    for i in 0..<10 where g.call("a", now: Double(i)) { rang += 1 }
    check(rang == CallGate.calls && g.call("b", now: 5) && g.call("a", now: 400), "at most \(CallGate.calls) calls in 5 minutes from each Mac")
    for i in 0..<4 { _ = g.call("c", now: 500 + Double(i)) }
    g.answered("c")
    check(g.call("c", now: 505), "a call you picked up clears the count")
    var log = ShareChatLog()
    let bob = SharePeer(id: "0123456789abcdef0123", name: "Bob Mac", trust: .friend)
    log.add(ShareNote(mine: false, at: Date(), event: .missed, state: .received), with: bob, unread: true)
    log.add(ShareNote(mine: true, at: Date(), event: .call, secs: 72, state: .sent), with: bob)
    check(log.unread == 1 && log.queued.isEmpty, "a missed call counts as unread, and is never sent again by itself")
    let f = dir.appendingPathComponent("calls.json")
    try? log.save(f)
    check(ShareChatLog.load(f) == log, "pings and calls are kept with the messages")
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

// MARK: Two Macs in step (Sync/): the pair and the exchange over the sealed pipe

/// A Mac with its settings; what it says goes through a greeting and sealed frames to the other one.
@MainActor final class Desk: SyncSource, SyncRoad {
    let who: ShareMe, pair_: URL
    var has: [String: Data], other: Desk?, off = false, older = false
    lazy var pair = SyncPair(source: self, file: pair_, asksFor: asksFor)
    var asksFor = 600.0
    init(_ w: ShareMe, _ h: [String: Data]) {
        who = w; has = h
        pair_ = FileManager.default.temporaryDirectory.appendingPathComponent("sync-\(UUID().uuidString).json")
    }
    var me: String { who.id }
    var mac: SyncBook.Mac { .init(id: me, name: who.name, host: "", route: "LAN", mine: true) }
    func now() -> SyncNow { var n = SyncNow(); for g in SyncGroup.allCases { n.groups[g] = has.filter { SyncGroup.of($0.key) == g } }; return n }
    func apply(_ c: [String: Data?]) { for (k, v) in c { has[k] = v } }
    func find(_ id: String) async -> SyncBook.Mac? { nil }

    private func line(_ m: SyncBook.Mac) async throws -> ShareChannel {
        guard let other, !off, !other.off else { throw ShareError.closed }
        let (a, b) = duplex(), me = who, them = other.who, pair = other.pair, old = other.older
        Task {
            guard let first = try? await ShareTalk.hear(b), let (ch, p) = try? await ShareTalk.helloAsServer(b, first: first, me: them) else { return b.close() }
            if old { _ = try? await ch.hear("ping"); try? await ch.say(ShareMsg(t: "pong", v: 2)); return b.close() }
            var box = ShareTalk.Inbox(room: { nil }, decide: { _, _ in false }, start: { throw ShareError.closed }, keep: { _, _ in throw ShareError.closed })
            box.pair = { w, p in await pair.heard(w, from: .init(id: p.id, name: p.name, host: "", route: "LAN", mine: true)) }
            box.match = SyncDesk(may: { p in await pair.may(p.id) }, take: { d, p in await pair.take(d, from: p.id) }, done: { d, p in await pair.done(d, from: p.id) })
            _ = try? await ShareTalk.receive(ch, from: p, inbox: box)
            b.close()
        }
        return try await ShareTalk.helloAsClient(a, me: me, expect: m.id).0
    }
    func pair(_ m: SyncBook.Mac, _ w: SyncWord) async throws { let ch = try await line(m); defer { ch.line.close() }; try await ShareTalk.pair(ch, w) }
    func match(_ m: SyncBook.Mac, _ d: Data, take: @escaping @MainActor (Data) -> Data?) async throws {
        let ch = try await line(m); defer { ch.line.close() }
        try await ShareTalk.match(ch, send: d) { await take($0) }
    }
}
func t(_ s: String) -> Data { Data("\"\(s)\"".utf8) }
@MainActor func syncChecks() async {
    let big = String(repeating: "x", count: 100_000)
    let a = Desk(alice, ["look.theme": t("smoke"), "command.1": t(big), "command.2": t(big + "2"), "command.3": t(big + "3")]), b = Desk(bob, ["look.theme": t("paper"), "command.9": t("df")])
    a.other = b; b.other = a; a.pair.road = a; b.pair.road = b
    check(a.pair.heard(.yes, from: b.mac) == false && a.pair.book == nil, "a yes nobody asked for makes no pair")
    check(a.pair.take(SyncPack().data(), from: b.me) == nil && a.pair.may(b.me) == "pair", "no pair, no exchange")
    var said: [String] = []
    a.pair.onFirst = { said.append("a \($0) \($1) \($2)") }; b.pair.onFirst = { said.append("b \($0) \($1) \($2)") }
    await a.pair.ask(b.mac, leads: true)
    check(b.pair.asked?.mac.id == a.me && b.pair.asked?.leads == false && b.pair.book == nil, "asked, and nothing happens before the yes")
    check(a.pair.heard(.yes, from: .init(id: "someone-else-0000", name: "Bob Mac", host: "", route: "LAN", mine: true)) == false, "a yes from another Mac of the same name")
    await b.pair.answer(true)
    check(a.pair.book?.mac.id == b.me && b.pair.book?.mac.id == a.me, "a pair on both")
    await a.pair.run()
    check(a.has == b.has && a.has["look.theme"] == t("smoke") && a.has["command.9"] == t("df"), "in step, in more than one frame")
    check(a.pair.trouble == nil && a.pair.book?.joining == false && a.pair.waiting == 0, "and quiet")
    try? await Task.sleep(for: .seconds(0.2))
    check(said.sorted() == ["a \(b.who.name) 5 0", "b \(a.who.name) 5 0"], "both Macs say once that the first exchange is over: \(said)")
    check(a.pair.book!.same(a.now()) && b.pair.book!.same(b.now()), "each confirmed by the other over the wire")
    let before = a.pair.book!.checked!; await a.pair.check(); check(a.pair.book!.checked! > before && !a.pair.working, "checked again")
    check(a.pair.may("someone-else-0000") == "pair", "a third Mac is not let in")
    b.off = true; a.has["look.theme"] = t("dial"); await a.pair.run()
    check(a.pair.trouble == .away && a.pair.waiting == 1, "the other Mac is off: it waits")
    check(!a.pair.book!.same(a.now()), "and is not called the same")
    b.off = false; await b.pair.run(); try? await Task.sleep(for: .seconds(0.2))   // the last word is on its way
    check(b.has["look.theme"] == t("dial") && a.pair.waiting == 0 && a.pair.trouble == nil, "back again, whoever calls")
    check(a.pair.book!.same(a.now()) && b.pair.book!.same(b.now()) && said.count == 2, "the same again, with no further notice")
    b.pair.stop(); await a.pair.run(); check(a.pair.trouble == .paused, "stopped there")
    b.has["look.theme"] = t("dusk"); b.pair.look(); b.pair.goOn(); await b.pair.run(); check(a.has["look.theme"] == t("dusk"), "an edit from while it was stopped goes over")
    a.pair.undo(a.pair.book!.lines[0].id); await a.pair.run(); check(b.has["look.theme"] == t("dial") && a.has == b.has, "taken back on both")
    b.older = true; await a.pair.run(); check(a.pair.trouble == .old, "an older Dev Buddy is told apart"); b.older = false
    check(a.pair.take(Data("{}".utf8), from: b.me) == nil && a.has == b.has, "rubbish from the pair changes nothing")
    let again = SyncPair(source: a, file: a.pair_); check(again.book == a.pair.book, "kept on disk")
    check((try? FileManager.default.attributesOfItem(atPath: a.pair_.path)[.posixPermissions] as? Int) == 0o600, "for this user only")
    b.pair.undoAll(); check(b.has == ["look.theme": t("paper"), "command.9": t("df")] && b.pair.book == nil, "as before the pair")
    await a.pair.run(); check(a.pair.trouble == .ended, "and the other Mac is told")
    a.pair.forget(); check(!FileManager.default.fileExists(atPath: a.pair_.path), "nothing left")
    await a.pair.ask(b.mac, leads: false); check(b.pair.asked?.leads == true, "start from the other one")
    await b.pair.answer(false); check(a.pair.asking == nil && a.pair.book == nil && a.pair.refused == .ended, "a no")
    await a.pair.ask(b.mac, leads: true); a.pair.cancelAsk(); try? await Task.sleep(for: .seconds(0.2)); check(b.pair.asked == nil, "taken back before the answer")
    let c = Desk(alice, [:]), e = Desk(bob, [:]); c.asksFor = 0.3; e.asksFor = 0.3; c.other = e; e.other = c; c.pair.road = c; e.pair.road = e
    await c.pair.ask(e.mac, leads: true); check(c.pair.asking != nil && e.pair.asked != nil, "waiting")
    try? await Task.sleep(for: .seconds(0.6)); check(c.pair.asking == nil && c.pair.refused == .away && e.pair.asked == nil, "nobody answered: the question goes on both")
    check(e.pair.heard(.yes, from: c.mac) == false && c.pair.heard(.yes, from: e.mac) == false && c.pair.book == nil, "and a late yes makes no pair")
}
await syncChecks()

print(failed == 0 ? "OK — \(passed) share checks passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
