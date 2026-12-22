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

    // The pretend program is a real binary, since the leftover check compares paths: the C source is built beside it.
    let dir = Tunnel.dir; try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let c = dir.appendingPathComponent("fake.c")
    try! "#include <stdio.h>\n#include <unistd.h>\nint main(void){fprintf(stderr,\"INF https://quiet-test-page.trycloudflare.com\\n\");for(;;)pause();}".write(to: c, atomically: true, encoding: .utf8)
    let cc = Process(); cc.executableURL = URL(fileURLWithPath: "/usr/bin/cc"); cc.arguments = ["-o", Tunnel.binary.path, c.path]; try! cc.run(); cc.waitUntilExit()
    try! Tunnel.version.write(to: dir.appendingPathComponent("version"), atomically: true, encoding: .utf8)

    let t = Tunnel.shared
    t.asks = { _, _ in false }
    var said: String?; t.start(.quick, port: 3000) { said = $0 }
    check(said != nil && t.stage == .off && pids() == nil, "saying no opens nothing")
    t.asks = { _, _ in true }
    t.start(.quick, port: 3000) { said = $0 }
    check(said == nil, "saying yes starts it")
    await until("the link is read from the log") { t.stage == .up && t.address == "https://quiet-test-page.trycloudflare.com" }
    let first = pids()!; check(alive(first), "its number is kept while it runs")
    t.start(.quick, port: 3001) { said = $0 }; check(said != nil && t.port == 3000, "one at a time")
    t.stop(); await until("stop closes it") { !alive(first) }
    check(t.stage == .off && pids() == nil, "nothing is left after stop")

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
