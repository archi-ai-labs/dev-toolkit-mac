import CryptoKit
import Foundation
import Network

// A second buddy in the Terminal, for trying file sharing on one Mac. It speaks the same wire as Dev Buddy (it is built
// from ShareWire, ShareTalk and NetLine), but keeps its own id, port and keys in a test folder, never in the keychain.
// Run it with Tests/Share/fake-buddy.sh.

let usage = """
fake-buddy.sh <command>

  serve             act as another Mac on the LAN that opened “Let the LAN send to me”: Dev Buddy finds it when you
                    drop a file on the buddy › Send to another buddy. Says yes to each file and checks it.
  send <file> [--slow MB/s]
                    send a file to Dev Buddy as a LAN Mac would. First, in Dev Buddy: buddy menu › Other buddies ›
                    Let the LAN send to me for 10 minutes. (--slow shows the progress)
  say <text>        send a message to Dev Buddy. From the LAN, its first message asks you once in the Messages window.
  ping              tap Dev Buddy on the shoulder. Only a trusted friend may: mark Fake Buddy as one there first.
  call [seconds]    call Dev Buddy, play a soft tone once it answers (10 seconds), then hang up. Friends only too.
  attack <name>     what someone on the network might try:
                      closed    connect while the LAN is not open, 6 times (5 failures block 127.0.0.1 for 10 min)
                      quiet     connect and say nothing (LAN open)
                      forged    sign the greeting with the wrong key (LAN open)
                      name      send a file named "../../Library/evil<RLO>gpj.app" (LAN open)
                      oversend  offer 10 bytes, send 11 (LAN open)
                      replay    send a sealed frame twice (LAN open)
                      flood     40 messages in a row (at most 30 a minute are taken)
  state             this fake buddy's id and folder

  FAKE_BUDDY_ANSWER=yes|no|late|busy|quiet|old fake-buddy.sh serve   how it takes your pings and calls: picks up and
                    plays a tone (the default), declines, lets it ring, or speaks like a Dev Buddy without calls.
  FAKE_BUDDY_TO=<this Mac's Tailscale IP> fake-buddy.sh send <file>   comes in over Tailscale, as one of your Macs.

Files it receives go to \(Fake.dir.path)/inbox.
"""

enum Fake {
    static let dir: URL = {
        // FAKE_BUDDY_DIR: a second fake buddy, with its own key (for trying two fakes against each other).
        let d = ProcessInfo.processInfo.environment["FAKE_BUDDY_DIR"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("devbuddy-fake")
        try? FileManager.default.createDirectory(at: d.appendingPathComponent("inbox"), withIntermediateDirectories: true)
        return d
    }()
    static let keyURL = dir.appendingPathComponent("signing.key")

    /// Its own signing key, in the test folder (never the keychain).
    static let key: Curve25519.Signing.PrivateKey = {
        if let d = try? Data(contentsOf: keyURL), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: d) { return k }
        let k = Curve25519.Signing.PrivateKey()
        try? k.rawRepresentation.write(to: keyURL, options: .atomic)
        return k
    }()
    static var me: ShareMe { ShareMe(key: key, name: "Fake Buddy") }
    /// FAKE_BUDDY_TO: another address of Dev Buddy, e.g. this Mac's Tailscale address, to come in as one of your Macs.
    static let app = NWEndpoint.hostPort(host: .init(ProcessInfo.processInfo.environment["FAKE_BUDDY_TO"] ?? "127.0.0.1"), port: .init(rawValue: ProcessInfo.processInfo.environment["FAKE_BUDDY_PORT"].flatMap(UInt16.init) ?? ShareWire.port)!)
    /// How it takes a ping or a call.
    static let answer = ProcessInfo.processInfo.environment["FAKE_BUDDY_ANSWER"] ?? "yes"
}

func say(_ s: String) { print(s); fflush(stdout) }
func die(_ s: String) -> Never { print(s); exit(1) }
func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

// MARK: Listening (serve)

/// Listens on a free port and says so by Bonjour, like Dev Buddy with the LAN open.
func listen() async -> Never {
    let l = try! NWListener(using: .tcp)
    l.service = NWListener.Service(name: "Fake Buddy", type: ShareWire.service, txtRecord: NWTXTRecord(["id": Fake.me.id]))
    l.newConnectionHandler = { c in Task.detached { await serve(NetLine(c, wait: ShareWire.helloWithin)) } }
    l.stateUpdateHandler = { s in if case .ready = s { say("Listening on port \(l.port?.rawValue ?? 0), shown on the LAN by Bonjour as \(Fake.me.id).") } }
    l.start(queue: .global())
    say("Waiting for files from Dev Buddy. Drop a file on the buddy › Send to another buddy › Fake Buddy. Ctrl-C to stop.")
    while true { try? await Task.sleep(for: .seconds(3600)) }
}

func serve(_ line: NetLine) async {
    defer { line.close() }
    do {
        try await line.start(within: 5)
        let first = try await ShareTalk.hear(line)
        switch first.t {
        case "who": try await ShareTalk.say(line, ShareMsg(t: "me", id: Fake.me.id, name: "Fake Buddy"))
        case "hi":
            let (ch, peer) = try await ShareTalk.helloAsServer(line, first: first, me: Fake.me)
            say("← \(peer.name) (\(peer.id)) greeted, signature checked.")
            line.limit(ShareWire.idle)
            if Fake.answer == "old" { return await old(ch) }
            let inbox = Fake.dir.appendingPathComponent("inbox")
            let url = try await ShareTalk.receive(ch, from: peer, inbox: .init(
                room: { nil },
                decide: { o, _ in
                    say("→ Offer: \(o.file) · \(size(o.size)) · \(ShareETA.words(o.secs)) over \(o.route) at \(ShareETA.speed(o.rate)). Saying yes.")
                    return true
                },
                start: { let u = inbox.appendingPathComponent(".part-\(UUID().uuidString)"); FileManager.default.createFile(atPath: u.path, contents: nil); return u },
                keep: { part, name in
                    let free = ShareName.free(name) { FileManager.default.fileExists(atPath: inbox.appendingPathComponent($0).path) }
                    let to = inbox.appendingPathComponent(free); try FileManager.default.moveItem(at: part, to: to); return to
                },
                progress: { o, n in if n == o.size { say("  all \(size(n)) arrived, checking SHA-256…") } },
                message: { text, id, p in say("💬 \(p.name): \(text)" + (id.map { "  [id \($0)]" } ?? "")); return .taken },
                react: { ref, e, p in say(e.isEmpty ? "  \(p.name) took back a reaction on \(ref)" : "  \(p.name) reacted \(e) to \(ref)"); return true },
                nudge: { p in say("👋 \(p.name) pings you."); return Fake.answer == "quiet" ? .quiet : .shown },
                call: { ch, p in
                    say("☎ \(p.name) calls. Answer: \(Fake.answer)")
                    if ["busy", "quiet"].contains(Fake.answer) { try? await ch.say(ShareMsg(t: "no", why: Fake.answer)); return }
                    await talk(ShareCall(ch, outgoing: false), seconds: 60) { c in
                        try? await Task.sleep(for: .seconds(2))
                        if Fake.answer != "late" { c.answer(Fake.answer != "no") }
                    }
                }))
            if let url { say("✓ Received \(url.lastPathComponent), SHA-256 matches. In \(inbox.path)") }
        default: say("? Unknown first message \(first.t)")
        }
    } catch { say("✗ Connection ended: \(error)") }
}

/// Before 1.29: answers "ping" without a version, and hangs up on what it does not know.
func old(_ ch: ShareChannel) async {
    while let m = try? await ch.hear() {
        guard m.t == "ping" else { return say("? \(m.t): an older Dev Buddy hangs up here") }
        try? await ch.say(ShareMsg(t: "pong"))
    }
    say("The caller saw an older Dev Buddy and sent nothing else.")
}

/// Runs a call: a soft tone goes out, and what comes in is counted. Hangs up `seconds` after the yes.
func talk(_ c: ShareCall, seconds: Double, begin: @escaping @Sendable (ShareCall) async -> Void = { _ in }) async {
    let got = Box(0), loud = Box(0.0)
    c.onState = { s in
        say("  \(s)")
        guard s == .talking else { return }
        Task.detached {
            let from = Date(); var n = 0
            while Date().timeIntervalSince(from) < seconds {
                // Two soft notes, half a second each.
                c.speak((0..<CallSound.samples).map { i in
                    let t = Double(n * CallSound.samples + i) / CallSound.rate
                    return Int16(1500 * sin(2 * .pi * (Int(t * 2) % 2 == 0 ? 440 : 550) * t))
                })
                n += 1
                let next = from.addingTimeInterval(Double(n) * 0.02).timeIntervalSinceNow
                if next > 0 { try? await Task.sleep(for: .seconds(next)) }
            }
            c.hangUp()
        }
    }
    c.onVoice = { s in got.set(got.get() + 1); loud.set(max(loud.get(), CallSound.level(s))) }
    c.onMuted = { say($0 ? "  their microphone is off" : "  their microphone is on") }
    Task.detached { await begin(c) }
    let end = await c.run()
    say("☎ Over: \(end). Voice in: \(got.get()) frames (\(String(format: "%.1f", Double(got.get()) * 0.02)) s), loudest \(String(format: "%.2f", loud.get())).")
}

func ping() async {
    do {
        let ch = try await connect(); defer { ch.line.close() }
        let r = try await ShareTalk.nudge(ch)
        say(r.quiet ? "✓ It arrived; its person is busy, so it only left a mark." : "✓ Dev Buddy looked up and sounded. Round trip \(String(format: "%.1f", r.rtt * 1000)) ms.")
    } catch { die("✗ Not taken: \(error)") }
}

// MARK: Connecting (send, attacks)

/// The connection, remembering the last frame it sent (for the replay attack).
final class RecLine: ShareLine, @unchecked Sendable {
    let base: NetLine, last = Box(Data())
    init(_ b: NetLine) { base = b }
    func send(_ d: Data) async throws { last.set(d); try await base.send(d) }
    func read(_ n: Int) async throws -> Data { try await base.read(n) }
    func close() { base.close() }
}

let notOpen = "Can't reach Dev Buddy on port \(ShareWire.port). In Dev Buddy: buddy menu › Other buddies › switch on “Let the LAN send to me”."

func connect(as me: ShareMe = Fake.me) async throws -> ShareChannel {
    let net: NetLine
    do { net = try await NetLine.open(Fake.app, within: 2) } catch { die(notOpen) }
    net.limit(ShareWire.helloWithin)
    do {
        let (ch, peer) = try await ShareTalk.helloAsClient(RecLine(net), me: me, expect: nil)
        say("→ Reached \(peer.name) (\(peer.id)), signature checked.")
        net.limit(ShareWire.idle)
        return ch
    } catch { die("✗ \(error): Dev Buddy closed the door. Is the LAN open in its menu?") }
}

func send(_ path: String, slow: Double?) async {
    let url = URL(fileURLWithPath: path)
    guard let n = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { die("No such file: \(path)") }
    do {
        let ch = try await connect()
        defer { ch.line.close() }
        var (rate, rtt) = try await ShareTalk.measure(ch)
        if let slow { rate = slow * 1_000_000 }
        let secs = ShareETA.seconds(size: Int64(n), rate: rate, rtt: rtt)
        say("Measured \(ShareETA.speed(rate)): \(url.lastPathComponent) (\(size(Int64(n)))) takes \(ShareETA.words(secs)). Asking Dev Buddy… answer on the buddy.")
        let began = Date(), shown = Box(0)
        let saved = try await ShareTalk.send(ch, url: url, offer: .init(file: url.lastPathComponent, size: Int64(n), folder: false, secs: secs, rate: rate, route: "LAN")) { done in
            if let slow { Thread.sleep(forTimeInterval: Double(ShareWire.chunk) / (slow * 1_000_000)) }
            let pct = Int(Double(done) / Double(max(n, 1)) * 100)
            if pct / 10 != shown.get() / 10 || done == n { shown.set(pct); say("  \(pct)%") }
        }
        say("✓ Saved on Dev Buddy as \(saved) in \(String(format: "%.1f", Date().timeIntervalSince(began))) s.")
    } catch { die("✗ Not sent: \(error)") }
}

func tell(_ text: String) async {
    do {
        let ch = try await connect()
        defer { ch.line.close() }
        (ch.line as? RecLine)?.base.limit(ShareWire.tellWithin)
        say("Sending… (a LAN Mac's first message waits for a yes in Dev Buddy's Messages window)")
        let shown = try await ShareTalk.tell(ch, text, id: UUID().uuidString)
        say(shown ? "✓ Dev Buddy took the message." : "⏳ Dev Buddy holds it until its person lets this Mac write (in the Messages list).")
    } catch { die("✗ Not taken: \(error)") }
}

func attack(_ name: String) async {
    switch name {
    case "closed":
        for i in 1...6 {
            let t = Date()
            do {
                let line = try await NetLine.open(Fake.app, within: 2)
                line.limit(3)
                try await ShareTalk.say(line, ShareMsg(t: "who"))
                let r = try? await ShareTalk.hear(line)
                say("try \(i): " + (r == nil ? "no answer, connection closed after \(String(format: "%.2f", Date().timeIntervalSince(t))) s"
                                             : "answered \(r!.t) (expected only while the LAN is open)"))
                line.close()
            } catch { say("try \(i): could not connect, the port is closed (Dev Buddy listens only for Tailscale or while the LAN is open)") }
        }
        say("Expected with the LAN closed: no answers, and 127.0.0.1 blocked for 10 minutes (quit and reopen Dev Buddy to clear).")
    case "forged":
        // A greeting with a key that is not the one it signs with: Dev Buddy must hang up.
        do {
            let net = try await NetLine.open(Fake.app, within: 2)
            net.limit(5); defer { net.close() }
            let eph = Curve25519.KeyAgreement.PrivateKey().publicKey.rawRepresentation, claimed = Curve25519.Signing.PrivateKey()
            try await ShareTalk.say(net, ShareMsg(t: "hi", name: "Your Mac mini", k: eph.base64EncodedString(), p: claimed.publicKey.rawRepresentation.base64EncodedString(), v: ShareWire.version))
            let m = try await ShareTalk.hear(net, "hi")
            try await ShareTalk.say(net, ShareMsg(t: "auth", sig: try Fake.key.signature(for: Data(m.t.utf8)).base64EncodedString()))
            try await ShareTalk.say(net, ShareMsg(t: "ping"))
            let r = try? await ShareTalk.hear(net)
            say(r == nil ? "✓ Dev Buddy checked the signature and hung up." : "✗ GOT \(r!)")
        } catch { die(notOpen) }
    case "quiet":
        do {
            let line = try await NetLine.open(Fake.app, within: 2)
            line.limit(60)
            let t = Date()
            say("Connected, saying nothing…")
            _ = try? await line.read(1)
            say("Dev Buddy closed it after \(String(format: "%.1f", Date().timeIntervalSince(t))) s (expected about \(Int(ShareWire.helloWithin)) s).")
        } catch { die(notOpen) }
    case "name":
        let f = Fake.dir.appendingPathComponent("evil.bin")
        try? Data("not really a picture".utf8).write(to: f)
        do {
            let ch = try await connect(); defer { ch.line.close() }
            let bad = "../../Library/LaunchAgents/evil\u{202E}gpj.app"
            say("Offering a file named \(bad.debugDescription). Answer Receive on the buddy to see where it lands.")
            let saved = try await ShareTalk.send(ch, url: f, offer: .init(file: bad, size: 20, folder: false, secs: 1, rate: 1e6, route: "LAN")) { _ in }
            say("Dev Buddy saved it as \(saved.debugDescription) in Downloads (no folders, no right-to-left mark).")
        } catch { die("Not sent: \(error)") }
    case "oversend":
        do {
            let ch = try await connect(); defer { ch.line.close() }
            say("Offering 10 bytes. Answer Receive on the buddy; then 11 bytes come.")
            try await ch.say(ShareMsg(t: "offer", file: "short.txt", size: 10, secs: 1, rate: 1e6, route: "LAN"))
            let a = try await ch.hear()
            guard a.t == "yes" else { return say("Dev Buddy said \(a.t) (\(a.why ?? "")).") }
            try await ch.push(.data, Data(count: 11))
            let r = try? await ch.hear()
            say(r == nil ? "✓ Dev Buddy cut the connection; nothing should be in Downloads." : "✗ GOT \(r!)")
        } catch { die("Failed: \(error)") }
    case "replay":
        do {
            let ch = try await connect(); defer { ch.line.close() }
            // Seal one ping, send it, then send the same bytes again.
            try await ch.say(ShareMsg(t: "ping"))
            _ = try await ch.hear("pong")
            say("A ping went through. Now the same sealed bytes again:")
            try await ch.line.send((ch.line as! RecLine).last.get())
            let r = try? await ch.hear()
            say(r == nil ? "✓ Dev Buddy refused the replayed frame and cut the connection." : "✗ GOT \(r!)")
        } catch { die("Failed: \(error)") }
    case "flood":
        var taken = 0, refused = 0
        for i in 1...40 {
            do { let ch = try await connect(); defer { ch.line.close() }; try await ShareTalk.tell(ch, "flood \(i)"); taken += 1 }
            catch { refused += 1 }
        }
        say(taken <= 30 ? "✓ Dev Buddy took \(taken) and turned down \(refused): the limit holds." : "✗ It took \(taken) messages")
    default: die(usage)
    }
}

// MARK: Run

let args = Array(CommandLine.arguments.dropFirst())
switch args.first {
case "serve": await listen()
case "send":
    guard args.count > 1 else { die("send <file> [--slow MB/s]") }
    let slow = args.firstIndex(of: "--slow").flatMap { args.count > $0 + 1 ? Double(args[$0 + 1]) : nil }
    await send(args[1], slow: slow)
case "say":
    guard args.count > 1 else { die("say <text>") }
    await tell(args.dropFirst().joined(separator: " "))
case "ping": await ping()
case "call": do { await talk(ShareCall(try await connect(), outgoing: true), seconds: args.count > 1 ? Double(args[1]) ?? 10 : 10) } catch { die("✗ \(error)") }
case "attack": await attack(args.count > 1 ? args[1] : "")
case "state": say("id \(Fake.me.id)\nfolder: \(Fake.dir.path)")
default: die(usage)
}
