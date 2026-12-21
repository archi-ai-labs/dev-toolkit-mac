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
