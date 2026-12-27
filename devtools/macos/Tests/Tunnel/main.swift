import Foundation

// Sharing a port (Tools/Tunnel.swift) with a pretend cloudflared in a temporary home folder: no network, nothing opened.
// Run with CFFIXED_USER_HOME set to an empty folder; it refuses to touch the real one.
/// The Keychain is not part of this: a named tunnel is tested with a made-up token.
enum KeyStore {
    nonisolated(unsafe) static var token: String?
    static func read(account: String) -> String? { token }
    static func save(_ v: String, account: String) -> Bool { false }
    static func delete(account: String) {}
}
var passed = 0
@MainActor func check(_ ok: Bool, _ what: String) { if ok { passed += 1 } else { print("✗ \(what)"); exit(1) } }
func alive(_ pid: Int32) -> Bool { kill(pid, 0) == 0 }
func pids() -> Int32? { (try? String(contentsOf: Tunnel.pidFile, encoding: .utf8)).flatMap { Int32($0) } }

Task { @MainActor in
    let given = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? ""
    guard !given.isEmpty, FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath() == URL(fileURLWithPath: given).resolvingSymlinksInPath() else { print("✗ needs a temporary CFFIXED_USER_HOME"); exit(1) }
    @MainActor func until(_ what: String, _ ok: @MainActor () -> Bool) async { for _ in 0..<300 { if ok() { return check(true, what) }; try? await Task.sleep(for: .milliseconds(20)) }; check(false, what) }

    check(Tunnel.quickArguments(5173) == ["tunnel", "--no-autoupdate", "--http-host-header", "localhost:5173", "--url", "http://localhost:5173"], "the dev server is asked for by the name it knows")

    // cloudflared's log. The connected, lost and retry lines are from a real run of 2026.12.2 on 23 December 2026; the
    // refusal has the shape its source gives it (supervisor/tunnel.go, tunnel_test.go), not seen from Cloudflare here.
    let t0 = "2026-12-23T00:42:11Z ", at = " connIndex=0 event=0 ip=198.41.200.23\n"
    let connected = t0 + "INF Registered tunnel connection connIndex=0 connection=84ce9281-1e4f-4453-a17e-8a3b3ead4a50 event=0 ip=198.41.200.23 key_exchange=X25519MLKEM768 location=hkg13 protocol=quic signature_algorithm=ECDSA\n"
    let dropped = t0 + "ERR Serve tunnel error error=\"accept stream listener error: failed to accept QUIC stream: timeout: no recent network activity\"" + at
    let retrying = t0 + "INF Retrying connection in up to 2s" + at
    let refused = t0 + "ERR Register tunnel error from server side error=\"Unauthorized: Invalid tunnel secret\"" + at
    let visitor = t0 + "ERR  error=\"Unable to reach the origin service: dial tcp 127.0.0.1:3000: connect: connection refused\" connIndex=0 dest=https://quiet-test-page.trycloudflare.com/Unauthorized?key=s3cret event=0 ip=198.41.200.23 type=http\n"
    let day = Date(timeIntervalSince1970: 1_798_000_000)
    func news(_ s: String) -> [TunnelLog.News] { var l = TunnelLog(); return l.take(s, now: day) }
    check(news(t0 + "INF |  https://maple-casual-moderate-notices.trycloudflare.com                                   |\n") == [.address("https://maple-casual-moderate-notices.trycloudflare.com")], "the address in its box")
    check(news(t0 + "ERR Error requesting error=\"Post \\\"https://api.trycloudflare.com/tunnel\\\": EOF\"\n").isEmpty, "Cloudflare's API in an error is not a link")
    check(news(connected) == [.connected] && news(connected + dropped + retrying) == [.connected, .lost, .lost], "connected, then lost")
    check(news(connected + dropped + retrying + refused) == [.connected, .lost, .lost, .lost, .refused], "a refusal is a refusal")
    check(news(connected + visitor) == [.connected], "a visitor's URL that says Unauthorized is not one")
    let whole = connected + dropped + retrying + refused + connected
    check(whole.indices.allSatisfy { i in var l = TunnelLog(); return l.take(String(whole[..<i]), now: day) + l.take(String(whole[i...]), now: day) == news(whole) }, "a line split anywhere over two reads counts once")
    var l = TunnelLog(); _ = l.take(connected + refused, now: day)
    check(l.take(t0 + "INF Initial protocol quic\n", now: day).isEmpty && l.refusals == 1, "an old refusal is not read again")
    for i in 1...9 { _ = l.take(refused, now: day + Double(i) * 32) }
    check(!l.linkIsGone && l.refusedFor == 288, "under 5 minutes of refusals the link may come back")
    _ = l.take(refused, now: day + 320); check(l.linkIsGone, "after 5 it is gone")
    _ = l.take(connected, now: day + 330); check(!l.linkIsGone && l.refusals == 0, "connecting clears it")
    _ = l.take(refused, now: day + 340); _ = l.take(refused, now: day + 40_000); check(!l.linkIsGone, "two refusals around a night's sleep are not enough")
    var four = TunnelLog(); _ = four.take(connected + connected.replacingOccurrences(of: "connIndex=0", with: "connIndex=1"), now: day)
    check(four.take(dropped, now: day).isEmpty && four.take(refused, now: day).isEmpty && !four.tokenIsRefused, "a named tunnel with another connection up is not lost")
    check(four.take(dropped.replacingOccurrences(of: "connIndex=0", with: "connIndex=1"), now: day) == [.lost], "it is when the last one goes")

    // The record: no token, no visitor's path, never long.
    let secret = String(repeating: "aB3", count: 20)
    check(TunnelLog.plain("INF token=\(secret) end") == "INF token=… end" && TunnelLog.plain("INF short-one end", secret: "short-one") == "INF … end", "no token in the record")
    check(!TunnelLog.plain(visitor).contains("s3cret") && TunnelLog.plain(visitor).contains("https://quiet-test-page.trycloudflare.com/…"), "nor what a visitor asked for")
    var long = TunnelLog(); _ = long.take(connected + t0 + "INF precheck complete hard_fail=false\n" + dropped, now: day); long.markLoss()
    _ = long.take(String(repeating: refused, count: 500), now: day)
    let rec = long.record("why", at: day)
    check(rec.contains("no recent network activity") && rec.contains("Unauthorized") && !rec.contains("precheck") && rec.count < 25_000, "it keeps how the loss began and the last lines, no more")
    check((1...5).reduce("") { TunnelLog.append("=== \($1)\nx\n", to: $0) } == "=== 3\nx\n=== 4\nx\n=== 5\nx\n", "the last three endings are kept")

    // Is the link open? DNS answers as the two resolvers send them.
    func dns(_ s: String) -> LinkCheck.DNS? { LinkCheck.dns(Data(s.utf8)) }
    check(dns(#"{"Status":3,"Authority":[{"name":"trycloudflare.com","type":6,"TTL":60,"data":"kevin.ns.cloudflare.com."}]}"#) == LinkCheck.DNS.none, "no such name: no record")
    check(dns(#"{"Status":0,"Answer":[{"name":"a.trycloudflare.com","type":1,"TTL":300,"data":"104.16.230.132"}]}"#) == .record("104.16.230.132"), "an A record is found")
    check(dns(#"{"Status":0,"Answer":[{"type":5,"data":"b.example."},{"type":1,"data":"104.16.231.132"}]}"#) == .record("104.16.231.132"), "behind an alias too")
    check(dns(#"{"Status":0}"#) == LinkCheck.DNS.none, "a name without an address is not a record")
    check(dns(#"{"Status":2}"#) == nil && dns("<html>") == nil, "a resolver in trouble, or a login page, says nothing about the name")
    let there = LinkCheck.DNS.record("104.16.230.132")
    check(!LinkCheck.opens(.none, edge: 200), "without a record nobody can open it")
    check(!LinkCheck.opens(there, edge: 530) && !LinkCheck.opens(there, edge: nil), "530, or no answer, is not open")
    check([200, 302, 404, 500, 502].allSatisfy { LinkCheck.opens(there, edge: $0) }, "any answer through the tunnel is open")
    check(LinkCheck.opens(.unreachable, edge: 200) && !LinkCheck.opens(.unreachable, edge: 530), "with DNS over HTTPS blocked, the link itself decides")
    check(LinkCheck.pause(waited: 0) == 5 && LinkCheck.pause(waited: 119) == 5 && LinkCheck.pause(waited: 120) == 15 && LinkCheck.pause(waited: 900) == 30, "it looks every 5 s at first, then less")
    check(!LinkCheck.isSlow(waited: 899) && LinkCheck.isSlow(waited: 900), "15 minutes is slow")
    let asked = LinkProbe.edgeArguments("a.trycloudflare.com", there)
    check(asked.contains("--resolve") && asked.contains("a.trycloudflare.com:443:104.16.230.132"), "the link is asked at the found IP, past this Mac's resolver")
    check(!LinkProbe.edgeArguments("a.trycloudflare.com", .unreachable).contains("--resolve"), "and by name only when DNS over HTTPS is blocked")

    // The pretend program is a real binary, since the leftover check compares paths: the C source is built beside it.
    let dir = Tunnel.dir; try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // It prints the address in its box, as cloudflared does, then whatever the test adds to `script`; "EXIT" ends it.
    let c = dir.appendingPathComponent("fake.c"), script = dir.appendingPathComponent("script")
    try! Data().write(to: script)
    try! """
    #include <stdio.h>
    #include <string.h>
    #include <unistd.h>
    int main(void) {
      setvbuf(stderr, NULL, _IONBF, 0);
      fprintf(stderr, "2026-12-23T00:41:44Z INF |  https://quiet-test-page.trycloudflare.com                                   |\\n");
      long at = 0; char b[8192];
      for (;;) {
        FILE *f = fopen("\(script.path)", "r");
        if (f) { fseek(f, at, SEEK_SET); size_t n = fread(b, 1, sizeof b - 1, f); fclose(f); b[n] = 0; at += n;
          char *e = strstr(b, "EXIT"); if (e) *e = 0;
          fwrite(b, 1, strlen(b), stderr); if (e) return 1; }
        usleep(5000);
      }
    }
    """.write(to: c, atomically: true, encoding: .utf8)
    func cloudflared(_ text: String) { let h = try! FileHandle(forWritingTo: script); try! h.seekToEnd(); try! h.write(contentsOf: Data(text.utf8)); try! h.close() }
    func fresh() { try! Data().write(to: script) }
    let cc = Process(); cc.executableURL = URL(fileURLWithPath: "/usr/bin/cc"); cc.arguments = ["-o", Tunnel.binary.path, c.path]; try! cc.run(); cc.waitUntilExit()
    try! Tunnel.version.write(to: dir.appendingPathComponent("version"), atomically: true, encoding: .utf8)

    let t = Tunnel.shared
    var name = LinkCheck.DNS.none, edge: Int? = nil, looks = 0, knocks = 0, opened: [Int] = [], clock = Date()
    t.askDNS = { _ in looks += 1; return name }
    t.askEdge = { _, _ in knocks += 1; return edge }
    t.pause = { _ in 0.01 }; t.now = { clock }; t.onOpen = { opened.append($0) }
    t.asks = { _, _ in false }
    var said: String?; t.start(.quick, port: 3000) { said = $0 }
    check(said != nil && t.stage == .off && pids() == nil, "saying no opens nothing")
    var questions = 0; t.asks = { _, _ in questions += 1; return true }
    t.ownPort = { 4411 }
    t.start(.quick, port: 4411) { said = $0 }
    check(said == L("Dev Buddy's own port can't be shared: it only answers programs on this Mac.",
                    "Không chia sẻ được cổng của chính Dev Buddy: cổng này chỉ trả lời chương trình trên máy này.") && questions == 0 && t.stage == .off && pids() == nil,
          "NOW's own port is refused before the question")
    t.asks = { _, _ in true }
    t.start(.quick, port: 3000) { said = $0 }
    check(said == nil, "saying yes starts it")
    await until("an address is not a link yet") { t.stage == .opening }
    await until("it keeps looking") { looks > 3 }
    check(t.stage == .opening && t.link == nil && t.json["address"] == nil && knocks == 0, "without a record the link is not shown, and the edge is not asked")
    name = there; edge = 530
    await until("then it asks the edge") { knocks > 2 }
    check(t.stage == .opening && t.link == nil && opened.isEmpty, "530 keeps it waiting")
    clock += 14 * 60; check(t.json["slow"] as? Bool == false && t.json["since"] as? Int == 840, "14 minutes: only the wait is shown")
    clock += 60; check(t.json["slow"] as? Bool == true && t.stage == .opening, "15 minutes: slow, and still open")
    t.keepWaiting(); check(t.json["slow"] as? Bool == false && t.json["since"] as? Int == 900, "waiting on hides the offer, the time goes on")
    let old = pids()!
    t.asks = { _, _ in false }; t.renew { said = $0 }
    check(said != nil && t.stage == .opening && pids() == old && alive(old), "another link asks first; a no keeps this one")
    t.asks = { _, _ in true }; t.renew { said = $0 }
    check(said == nil && t.port == 3000 && pids() != old, "a yes starts another for the same port")
    await until("and ends the old one") { !alive(old) }
    edge = 404
    await until("any answer opens it") { t.stage == .up && t.link == "https://quiet-test-page.trycloudflare.com" }
    check(opened == [3000] && t.json["slow"] == nil, "and it is told once")
    let after = looks; try? await Task.sleep(for: .milliseconds(100)); check(looks == after, "it stops looking once open")
    t.renew { said = $0 }; check(said != nil && t.stage == .up, "an open link is not replaced")
    let first = pids()!; check(alive(first), "its number is kept while it runs")
    t.start(.quick, port: 3001) { said = $0 }; check(said != nil && t.port == 3000, "one at a time")
    t.stop(); await until("stop closes it") { !alive(first) }
    check(t.stage == .off && pids() == nil, "nothing is left after stop")

    edge = 530; t.start(.quick, port: 3000) { said = $0 }
    await until("a second one waits") { t.stage == .opening }
    t.stop(); let quiet = looks; edge = 200; try? await Task.sleep(for: .milliseconds(100))
    check(looks <= quiet + 1 && t.stage == .off && opened.count == 1, "stop ends the looking, and a late answer changes nothing")
    t.start(.quick, port: 3000) { said = $0 }; edge = 530
    await until("a third one waits") { t.stage == .opening }
    t.asks = { _, _ in t.stop(); return true }; t.renew { said = $0 }
    check(said != nil && t.stage == .off && pids() == nil, "a yes that comes after the wait has ended starts nothing")
    t.asks = { _, _ in true }; t.start(.quick, port: 3000) { said = $0 }
    await until("a fourth one waits") { t.stage == .opening }
    kill(pids()!, SIGKILL); await until("cloudflared gone: said so") { t.stage == .failed }
    let ended = looks; try? await Task.sleep(for: .milliseconds(100)); check(looks <= ended + 1 && t.link == nil, "and no more looking")
    t.stop()

    // A lost connection, and Cloudflare's no. cloudflared goes on by itself, so it is left running.
    func record() -> String { (try? String(contentsOf: Tunnel.recordFile, encoding: .utf8)) ?? "" }
    try? FileManager.default.removeItem(at: Tunnel.recordFile)
    fresh(); edge = 200; opened = []; t.start(.quick, port: 3000) { said = $0 }
    await until("shared again") { t.stage == .up }
    let running = pids()!
    cloudflared(connected + dropped + retrying)
    await until("a lost connection is said") { t.stage == .lost }
    check(t.link == nil && t.json["address"] == nil && t.json["gone"] as? Bool == false && alive(running) && pids() == running, "the link is taken back, cloudflared is left alone")
    cloudflared(String(refused.prefix(60))); try? await Task.sleep(for: .milliseconds(60)); cloudflared(String(refused.dropFirst(60)))
    try? await Task.sleep(for: .milliseconds(80))
    check(t.stage == .lost && t.error == nil && alive(running), "one refusal ends nothing and names no token")
    edge = 530; cloudflared(connected)
    await until("connected again: the link is tried before it is shown") { t.stage == .opening }
    check(t.link == nil, "still not shown"); edge = 200
    await until("and shown once it answers") { t.stage == .up }
    check(t.link == "https://quiet-test-page.trycloudflare.com" && opened == [3000], "the same link, and no second notice")
    cloudflared(visitor); try? await Task.sleep(for: .milliseconds(80)); check(t.stage == .up, "a visitor cannot end it")
    cloudflared(dropped); await until("lost once more") { t.stage == .lost }
    for _ in 0..<6 { let n = t.json["gone"] as? Bool; cloudflared(refused); try? await Task.sleep(for: .milliseconds(40)); clock += 61; check(n == false, "not gone yet") }
    cloudflared(refused); await until("refused for minutes: gone") { t.json["gone"] as? Bool == true }
    check(t.stage == .lost && alive(running) && record().isEmpty, "it still runs until the user chooses")
    fresh(); t.renew { said = $0 }; check(said == nil && t.port == 3000, "a new link for the same port, after a yes")
    await until("the old one ends") { !alive(running) }
    check(record().contains("Unauthorized") && record().contains("no recent network activity"), "why is kept")
    check((try? FileManager.default.attributesOfItem(atPath: Tunnel.recordFile.path)[.posixPermissions]) as? Int == 0o600, "for this user only")

    await until("the new one opens") { t.stage == .up }
    cloudflared(connected + refused + "EXIT")
    await until("it ends by itself") { t.stage == .failed }
    check(t.error == L("Cloudflare closed the link to port 3000.", "Cloudflare đã đóng link cổng 3000.") && t.port == 3000 && t.link == nil, "said in plain words, the port is kept for another link")
    check(record().contains("cloudflared ended, code 1") && record().contains("Unauthorized"), "with its last words")
    t.asks = { _, _ in false }; t.renew { said = $0 }; check(said != nil && t.stage == .failed && pids() == nil, "another one asks first")
    fresh(); t.asks = { _, _ in true }; t.renew { said = $0 }; check(said == nil, "and starts after a yes")
    await until("then it opens") { t.stage == .up }
    cloudflared("EXIT"); await until("an end without a refusal") { t.stage == .failed }
    check(t.error == L("The link to port 3000 is closed: the connection to Cloudflare ended.", "Link cổng 3000 đã đóng: kết nối tới Cloudflare đã dừng."), "does not blame Cloudflare")
    t.stop()

    // A named tunnel: a real refusal is still about the token.
    KeyStore.token = "named-token-for-the-test"
    fresh(); t.start(.named, port: nil) { said = $0 }; cloudflared(refused)
    try? await Task.sleep(for: .milliseconds(80)); check(t.stage == .starting, "one refusal may be new credentials still spreading")
    clock += 6; cloudflared(connected); await until("then it connects") { t.stage == .up }
    cloudflared(dropped); await until("it can be lost too") { t.stage == .lost }
    for _ in 0..<3 { cloudflared(refused); try? await Task.sleep(for: .milliseconds(60)); clock += 6 }
    await until("refused again and again: the token") { t.stage == .failed }
    check(t.error == L("Cloudflare refused the token.", "Cloudflare từ chối token.") && pids() == nil && !record().contains("named-token-for-the-test"), "said as before, and stopped")
    t.stop(); KeyStore.token = nil; fresh()

    // The app went away without stopping it.
    let lost = Process(); lost.executableURL = Tunnel.binary; lost.standardError = FileHandle.nullDevice; try! lost.run()
    try! "\(lost.processIdentifier)".write(to: Tunnel.pidFile, atomically: true, encoding: .utf8)
    Tunnel.stopLeftover(); await until("a leftover is stopped at the next launch") { !lost.isRunning }
    check(pids() == nil, "and forgotten")
    let other = Process(); other.executableURL = URL(fileURLWithPath: "/bin/sleep"); other.arguments = ["20"]; try! other.run()
    try! "\(other.processIdentifier)".write(to: Tunnel.pidFile, atomically: true, encoding: .utf8)
    Tunnel.stopLeftover(); try? await Task.sleep(for: .milliseconds(200))
    check(other.isRunning, "a number reused by another program is left alone"); other.terminate()
    print("OK — \(passed) tunnel checks passed"); exit(0)
}
RunLoop.main.run()
