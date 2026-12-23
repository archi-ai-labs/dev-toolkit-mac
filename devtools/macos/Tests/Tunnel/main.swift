import Foundation

// Sharing a port (Tools/Tunnel.swift) with a pretend cloudflared in a temporary home folder: no network, nothing opened.
// Run with CFFIXED_USER_HOME set to an empty folder; it refuses to touch the real one.
/// The Keychain is not part of this: the tests only share for a while, without a token.
enum KeyStore {
    static func read(account: String) -> String? { nil }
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
    let c = dir.appendingPathComponent("fake.c")
    try! "#include <stdio.h>\n#include <unistd.h>\nint main(void){fprintf(stderr,\"INF https://quiet-test-page.trycloudflare.com\\n\");for(;;)pause();}".write(to: c, atomically: true, encoding: .utf8)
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
