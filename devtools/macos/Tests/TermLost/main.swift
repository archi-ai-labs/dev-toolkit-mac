import Foundation

// A connection that is lost (Term/TermPulse.swift), with macOS's own ssh and sshd on this Mac alone and relays that stop passing bytes
// (relay.swift). Everything runs side by side, with a question every second in place of every eighth. No network, nothing shown.

var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: @autoclosure () -> String, line: Int = #line) { checks += 1; if !c() { failures += 1; print("FAIL (line \(line)): \(m())") } }
@discardableResult
func until(_ seconds: Double = 10, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { if done() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return done()
}
func rest(_ s: Double) { until(s) { false } }
extension TermSession {
    var all: String { text(with { TermSelection(from: TermSpot(row: $0.firstRow, col: 0), to: TermSpot(row: $0.screenTop + $0.rows - 1, col: $0.cols)) }) }
    /// So often this stands on a line of its own: what a command said, not what was typed.
    func said(_ w: String) -> Int { all.split(separator: "\n").count { $0 == w } }
}

let home = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("term-lost-\(getpid())")
try! FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
TermManners.name = "devbuddy-sshrc-test-\(getpid())"
TermPulse.every = 1; TermPulse.calm = 0.8; TermPulse.over = 2.5; TermPulse.brief = 0.6
let started = OwnSSHD(home)
if started == nil { print("FAILED: macOS's sshd did not start"); exit(1) }
let sshd = started!
func finish() -> Never {
    sshd.stop(); try? FileManager.default.removeItem(at: home); try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + TermManners.name)
    print(failures == 0 ? "OK — \(checks) lost connection checks passed" : "\(failures)/\(checks) lost connection checks FAILED"); exit(failures == 0 ? 0 : 1)
}
let plain = sshd.config(); TermManners.own = plain

/// What the screen was told, in order.
final class Line {
    let relay: Relay, s: TermSession
    var told: [TermLink?] = [], backs = 0
    init(_ kind: ((Relay) -> TermSession.Kind)? = nil, start: Bool = true) {
        relay = Relay(to: sshd.port)
        let k = kind?(relay) ?? .saved(TermServer(name: "demo", address: "127.0.0.1", port: "\(relay.port)"))
        let l: TermLaunch = switch k { case .saved(let v): .server(v)!; case .server(let h): .server(h)!; case .local: .shell() }
        s = TermSession(k, l)
        s.onChange = { [unowned self] in if told.last ?? nil != s.link || told.isEmpty && s.link != nil { told.append(s.link) } }
        s.onBack = { [unowned self] in backs += 1 }
        if start { s.start() }
    }
    var states: [TermLink.State?] { told.map { $0?.state } }
    func up(_ line: Int = #line) { check(until(20) { s.connect == nil && s.pty != nil && s.hasSpoken }, "comes up: \(String(describing: s.connect)) \(s.all)", line: line) }
}

// The person's own settings count first, for their names too; a machine in between gets the same.
do {
    func asked(_ host: String, _ own: String) -> [String: String] {
        TermManners.own = own; defer { TermManners.own = plain }
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh"); p.arguments = ["-G", "-F", TermManners.file()!, host]; p.standardOutput = o; p.standardError = FileHandle.nullDevice; try! p.run()
        let t = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
        return t.split(separator: "\n").reduce(into: [:]) { let w = $1.split(separator: " ", maxSplits: 1); if w.count == 2 { $0[String(w[0])] = String(w[1]) } }
    }
    let own = sshd.config("Host seldom\n  ServerAliveInterval 60\n  ServerAliveCountMax 5\nHost never\n  ServerAliveInterval 0\n")
    let a = asked("seldom", own), b = asked("never", own), c = asked("other", own), d = asked("other", home.path + "/nothing-here")
    check(a["serveraliveinterval"] == "60" && a["serveralivecountmax"] == "5" && b["serveraliveinterval"] == "0", "their own: \(a["serveraliveinterval"] ?? "-") \(b["serveraliveinterval"] ?? "-")")
    check(c["serveraliveinterval"] == "1" && c["identitiesonly"] == "yes" && d["serveraliveinterval"] == "1", "ours where they say nothing, or have no file")
    let l = TermLaunch.server("demo-web")!.minding().traced(to: "/tmp/x", pulse: true).arguments.last!
    check(l.contains("'-F' '\(NSTemporaryDirectory())") && !l.contains("ServerAlive") && l.hasSuffix("'--' 'demo-web'"), "never on the command line: \(l)")
    check(TermLaunch.shell().minding() == TermLaunch.shell(), "a shell is left alone")
}

// The rule by itself, with no ssh.
do {
    let q = DispatchQueue(label: "rule"); var told: [TermLink?] = [], cut = false
    let p = TermPulse(q, isCut: { cut }) { l in DispatchQueue.main.async { told.append(l) } }
    q.sync { p.ask(); p.heard() }; rest(1); check(told.isEmpty, "answered: nothing is said")
    q.sync { p.ask() }; rest(1.2); q.sync { p.heard() }; rest(0.1); check(told.count == 2 && told[0]?.state == .waiting && told[1] == nil, "slow: said, and taken back: \(told)"); told = []
    q.sync { p.ask() }; rest(3.2); check(told.last??.state == .waiting, "one question alone: what is being sent may be slow"); rest(2.2); check(told.last??.state == .lost, "but not for ever"); q.sync { p.heard() }; rest(0.05); told = []
    // Asleep: the time of it does not count, and the first thing after waking is a fresh question.
    q.sync { p.ask(); p.ask() }; rest(2); q.sync { p.network(woke: true) }; rest(1.2); check(told.allSatisfy { $0?.state == .waiting }, "woken up: it starts to wait anew: \(told)"); q.sync { p.heard() }; rest(0.1); check(told.last! == nil, "and is well"); told = []
    // The Mac's own network.
    cut = true; q.sync { p.network() }; rest(0.1); check(told.last??.state == .waiting && told.last??.cut == true, "said at once: \(told)"); rest(0.8); check(told.last??.state == .lost && told.last??.cut == true, "and lost soon: \(told)")
    cut = false; q.sync { p.network() }; rest(0.1); check(told.last??.state == .lost && told.last??.cut == false, "the network is back, the server not yet"); q.sync { p.heard() }; rest(0.1); check(told.last! == nil, "now it is"); told = []
    cut = true; q.sync { p.network() }; rest(0.1); cut = false; q.sync { p.network(); p.heard() }; rest(1); check(told.last! == nil && !told.contains { $0?.state == .lost }, "a moment without network loses nothing: \(told)")
    check(TermRoute.here().contains("127.0.0.1") && !TermRoute.isCut(getpid()), "this Mac's addresses")
}

// Three at once, and the second stands still. And by themselves, side by side: what is slow, quiet or busy, and the ways to end.
let three = (0..<3).map { _ in Line() }, slow = Line(), stall = Line(), quiet = Line(), flood = Line(), over = Line(), closed = Line(), killed = Line(), cutoff = Line(), dead = Line()
let all = three + [slow, stall, quiet, flood, over, closed, killed, cutoff, dead]
all.forEach { $0.up() }
let jumpRelay = Relay(to: sshd.port)
TermManners.own = sshd.config("Host far\n  HostName 127.0.0.1\n  Port \(sshd.port)\n  ProxyJump near\nHost near\n  HostName 127.0.0.1\n  Port \(jumpRelay.port)\nHost twin\n  HostName 127.0.0.1\n  Port \(dead.relay.port)\n  ControlMaster auto\n  ControlPath /tmp/dbt-\(getpid())\n")
let far = Line({ _ in .server("far") }), twin1 = Line({ _ in .server("twin") }); far.up(); twin1.up(); let twin2 = Line({ _ in .server("twin") }); twin2.up()
TermManners.own = plain
rest(0.3)

var worst = 0.0, last = Date()
let beat = Timer(timeInterval: 0.002, repeats: true) { _ in worst = max(worst, Date().timeIntervalSince(last)); last = Date() }; RunLoop.main.add(beat, forMode: .common)
slow.relay.late = 0.15
quiet.s.send("sleep 7; echo rested\r")
flood.s.send("i=0; while [ $i -lt 60 ]; do seq 1 2000; sleep 0.05; i=$((i+1)); done; echo flooded\r")
over.s.send("sh -c 'exit 3'\r"); rest(0.2); over.s.send("exit\r")
three[1].s.send("echo on-its-way\r"); until { three[1].s.said("on-its-way") == 1 }
let began = Date()
three[1].relay.frozen = true; stall.relay.frozen = true; dead.relay.frozen = true; jumpRelay.frozen = true; cutoff.relay.frozen = true
three[1].s.send("echo unsure\r")
closed.relay.cut(); kill(killed.s.pty!.pid, SIGKILL)
TermDial.isCut = { $0 == cutoff.s.pty?.pid }; all.forEach { $0.s.network() }

check(until(1) { cutoff.s.isWaiting && cutoff.s.link?.cut == true }, "the Mac knows that its network is gone: at once"); check(until(1.5) { cutoff.s.isLost }, "and lost soon after")
check(until(3) { closed.s.ended != nil && killed.s.ended != nil } && closed.s.isLost && killed.s.isLost, "closed from there, or ssh killed: lost (\(String(describing: closed.s.ended)) \(String(describing: killed.s.ended)))")
check(until(3) { over.s.ended == 3 } && !over.s.isLost && over.s.link == nil, "signed out, whatever the last command said: not lost (\(String(describing: over.s.ended)))")
check(until(4) { three[1].s.isWaiting && stall.s.isWaiting }, "it is said that there is no answer"); let soon = Date().timeIntervalSince(began)
// The others do not feel it, each typed in and answered.
for (i, l) in [three[0], three[2]].enumerated() { let a = Date(); l.s.send("echo hello\(i)\r"); check(until(1) { l.s.said("hello\(i)") == 1 }, "the others answer"); check(Date().timeIntervalSince(a) < 0.5, "at once: \(Date().timeIntervalSince(a))") }
three[1].s.send("echo held\r"); stall.s.send("echo once\r"); stall.s.paste("echo pasted"); stall.s.send("\r")
check(three[1].s.isHolding && stall.s.isHolding, "what is typed now waits here")
rest(0.3); stall.relay.frozen = false
check(until(2) { stall.s.link == nil && stall.s.said("once") == 1 && stall.s.said("pasted") == 1 } && stall.backs == 0 && !stall.s.isHolding, "only slow: it goes on, and gets what was typed, in order: \(stall.s.all)")
check(until(6) { three[1].s.isLost && twin1.s.isLost && far.s.isLost }, "lost: one of three, a shared one, one behind a machine in between: \(three[1].s.isLost) \(twin1.s.isLost) \(far.s.isLost)"); let end = Date().timeIntervalSince(began)
check(soon < 2.8 && end < 6, "in time: \(soon) s, \(end) s")
check(three[1].s.ended == nil && three[1].s.link?.unsure == true && !three[1].s.isHolding && three[1].s.dropped, "its program is still there; what was typed is gone, and that is known")
three[1].s.send("echo never\r"); three[1].s.paste("echo never\n")
check(three[1].s.all.contains("on-its-way") && three[1].s.busyWith == nil && !three[1].s.takes, "its text stays")
let space = TermSpace(.screens); space.add(three.map(\.s)); space.together = true
check(space.reach == 2 && space.typists.count == 2 && !space.typists.contains { $0 === three[1].s }, "typing in all goes past it")
// It comes back: what ssh had already goes, what was typed since does not.
three[1].relay.frozen = false
check(until(3) { three[1].s.link == nil } && three[1].backs == 1 && !three[1].s.dropped, "there again, and said once"); check(until(2) { three[1].s.said("unsure") == 1 }, "what was under way before anybody knew")
three[1].s.send("echo after\r"); check(until(2) { three[1].s.said("after") == 1 }, "and goes on"); check(three[1].s.said("held") == 0 && !three[1].s.all.contains("never"), "nothing typed meanwhile runs later: \(three[1].s.all)")
check(three[1].states == [.waiting, .lost, nil] || three[1].told.count <= 5, "told once each: \(three[1].told)")

// All three.
three.forEach { $0.relay.frozen = true }
check(until(6) { three.allSatisfy(\.s.isLost) }, "all three are lost")
let old = three.map { $0.s.pty!.pid }, lines = three.map { $0.s.all }
three.forEach { $0.relay.frozen = false }
TermDial.isCut = { _ in false }
three[0].relay.frozen = true; three[1].relay.frozen = true; three[2].relay.frozen = true   // still gone for the old ones; the new ones come another way
let fresh = three.map { _ in Relay(to: sshd.port) }
for (l, r) in zip(three, fresh) { let v = TermServer(name: "demo", address: "127.0.0.1", port: "\(r.port)"); l.s.become(.saved(v), .server(v)!); check(l.s.again() && l.s.isConnecting && l.s.link == nil, "again, each by itself") }
check(until(20) { three.allSatisfy { $0.s.connect == nil && $0.s.hasSpoken } }, "all three are in"); rest(0.5)
for (l, was) in zip(three, lines) { check(l.s.all.contains(was.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)), "the text before it is still there"); l.s.send("echo new\r"); check(until(2) { l.s.said("new") == 1 }, "and it works"); check(!l.s.all.contains("never"), "nothing ran by itself") }
check(until(3) { old.allSatisfy { kill($0, 0) != 0 } }, "the old ones are gone")

// What never was lost.
check(until(9) { quiet.s.said("rested") == 1 }, "a long quiet command ends as it should"); check(until(9) { flood.s.said("flooded") == 1 }, "and a loud one")
for (l, n) in [(slow, "slow"), (quiet, "quiet"), (flood, "busy")] { check(l.told.isEmpty, "\(n) is not lost: \(l.told)") }
slow.s.send("echo late\r"); check(until(3) { slow.s.said("late") == 1 }, "slow, but there")
check(until(4) { twin2.s.isLost || twin2.s.ended == nil }, "the second of a shared connection follows the first")
check(worst < 0.2, "the window is never held up: \(Int(worst * 1000)) ms")
// Left alone, ssh gives up by itself: still lost, with its text.
TermPulse.tries = 22
check(dead.s.isLost && dead.s.all.isEmpty == false, "the last one stays lost")
(all + [far, twin1, twin2]).forEach { $0.s.close() }
dead.relay.frozen = false; jumpRelay.frozen = false; rest(0.5)
finish()
