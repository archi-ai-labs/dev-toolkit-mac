import Foundation

// Tests for a tab's program (Term/TermPty.swift, TermSession.swift): real programs of macOS on a pseudo-terminal, a stand-in
// for ssh, no network. They start and stop processes, so this suite always runs.

var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: @autoclosure () -> String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m())") }
}
func until(_ seconds: Double = 5, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { if done() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    return done()
}
func run(_ script: String, cols: Int = 80, rows: Int = 24) -> TermSession {
    let s = TermSession(.local, TermLaunch(path: "/bin/sh", arguments: ["sh", "-c", script], environment: TermLaunch.environment()), cols: cols, rows: rows)
    check(s.start(), "starts")
    return s
}
extension TermSession {
    var all: String { with { TermSelection(from: TermSpot(row: $0.firstRow, col: 0), to: TermSpot(row: $0.screenTop + $0.rows - 1, col: $0.cols)) }.pipe(text) }
}
extension TermSelection { func pipe(_ f: (TermSelection) -> String) -> String { f(self) } }

var s = run("tty; stty size; test -t 0 && test -t 1 && test -t 2 && echo three; echo done; exit 7", cols: 91, rows: 33)
check(until { s.ended != nil } && s.ended == 7, "exit code: \(String(describing: s.ended))")
check(s.all.contains("/dev/ttys") && s.all.contains("33 91") && s.all.contains("three"), "a terminal of its own size: \(s.all)")

// Nothing of the app is handed on.
s = run("ls /dev/fd | tr '\\n' ' '; env | grep -c SECRET; ps -o tpgid=,pgid= -p $$")
check(until { s.ended != nil } && !s.all.contains(" 5 ") && s.all.contains(" 0\n"), "no open files, no surroundings: \(s.all)")

// All output arrives, however fast, and in order.
s = run("i=0; seq 1 50000; echo end")
check(until(20) { s.ended != nil } && s.all.contains("49999\n50000\nend") && s.with { $0.history.count } == 10_000, "a flood is whole")

// Ctrl-C in the middle of one.
s = run("trap 'echo stopped; exit 3' INT; while :; do echo xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx; done")
check(until { s.with { $0.history.count } > 5000 }, "flooding")
let before = Date(); s.send([3])
check(until(3) { s.ended != nil } && s.ended == 3, "Ctrl-C ends it")
check(Date().timeIntervalSince(before) < 0.5, "at once: \(Date().timeIntervalSince(before)) s")

// A program that is not read waits instead of filling memory, and goes on afterwards.
s = run("yes | head -c 3000000 | wc -c >/dev/null; seq 1 200000 | tail -1; echo end"); check(until(20) { s.ended != nil } && s.all.contains("200000"), "pipes")

// Typing, a long paste, Vietnamese.
s = run("stty -echo; cat > /dev/null; echo eof"); _ = until(0.3) { false }
s.paste(String(repeating: "dòng chữ dài\n", count: 20000)); s.send([4]); check(until(20) { s.ended != nil }, "a long paste gets through")
s = run("read a; echo \"[$a]\""); _ = until(0.2) { false }
s.send("lỗix"); s.send([0x7F]); s.send([0x7F]); s.send("i\r"); check(until { s.ended != nil } && s.all.contains("[lỗi]"), "Backspace takes a whole letter: \(s.all)")

// Size, title, the program in front.
s = run("trap 'stty size' WINCH; printf '\\033]0;name\\007'; while :; do sleep 0.05; done")
check(until { s.with { $0.title } == "name" }, "title")
s.resize(cols: 50, rows: 10); check(until { s.all.contains("10 50") }, "told about a new size")
check(until { s.busyWith == nil }, "a script's own commands are not another program")
let pid = s.pty!.pid
s.close(); check(until { kill(pid, 0) != 0 }, "closing ends it")
let shell = TermSession(.local, TermLaunch(path: "/bin/zsh", arguments: ["zsh", "-f", "-i"], environment: TermLaunch.environment())); shell.start()
_ = until(0.5) { false }
shell.send("sleep 300\r"); check(until { shell.busyWith == "sleep" }, "the program in front: \(shell.busyWith ?? "none")")
let zsh = shell.pty!.pid
shell.close(); check(until { kill(zsh, 0) != 0 }, "a shell and its program end")
s = run("trap '' HUP TERM INT; while :; do sleep 1; done"); let stubborn = s.pty!.pid; _ = until(0.2) { false }
s.close(); check(until(4) { kill(stubborn, 0) != 0 }, "one that will not hang up is ended too")

// Again after it ended.
s = run("echo once"); check(until { s.ended != nil }, "ends"); check(s.start() && until { s.ended != nil } && s.all.contains("once\nonce"), "starts again below: \(s.all)")
check(!TermSession(.local, TermLaunch(path: "/nowhere/x", arguments: ["x"], environment: [:])).start(), "a missing program is said to be missing")

// A stand-in for ssh gets the name, and nothing else.
let fake = NSTemporaryDirectory() + "fake-ssh-\(getpid())"
try! "#!/bin/sh\necho \"args: $*\"; tty\n".write(toFile: fake, atomically: true, encoding: .utf8); chmod(fake, 0o755)
s = TermSession(.server("demo-web"), TermLaunch.server("demo-web", ssh: fake)!); s.start()
check(until(10) { s.ended != nil } && s.all.contains("args: -- demo-web") && s.all.contains("/dev/ttys"), "ssh: \(s.all)")
let own = TermServer(name: "Demo", address: "demo.example", user: "me", port: "2222", key: "/tmp/a key")
s = TermSession(.saved(own), TermLaunch.server(own, ssh: fake)!); s.start()
check(until(10) { s.ended != nil } && s.all.contains("args: -p 2222 -i /tmp/a key -o IdentitiesOnly=yes -- me@demo.example"), "a saved server: \(s.all)")
try? FileManager.default.removeItem(atPath: fake)

// What the tabs cost: a program that keeps one core busy, found by the device it sits on.
s = run("yes > /dev/null & yes=$!; sleep 0.1; echo go; read x; kill $yes")
check(until { s.all.contains("go") }, "busy")
let device = s.pty?.device ?? 0
check(device != 0, "the device is known")
var meter = TermMeter()
meter.sample([device]); _ = until(1) { false }; meter.sample([device])
check(meter.cpu > 40 && meter.cpu < 130, "one busy core: \(meter.cpu)")
check(meter.programs > 500_000 && meter.programs < 200 << 20, "its programs' memory: \(meter.programs)")
s.send("\r"); check(until { s.ended != nil }, "ends"); meter.sample([device]); check(meter.programs == 0, "nothing left: \(meter.programs)")
check(TermWork.total > 0, "its own work is counted")

// Full-screen programs that come with macOS: they start, draw, and give the screen back.
let sample = NSTemporaryDirectory() + "term-sample-\(getpid()).txt"
try! (1...300).map { "row \($0)" }.joined(separator: "\n").write(toFile: sample, atomically: true, encoding: .utf8)
struct App { var command: String, shows: String, keys: String, then: String, quit: String }
let apps = [App(command: "vim -u NONE -N '\(sample)'", shows: "row 5", keys: "Goadded line\u{1b}", then: "added line", quit: ":q!\r"),
            App(command: "less '\(sample)'", shows: "row 5", keys: "G", then: "row 300", quit: "q"),
            App(command: "top -s 1", shows: "Processes:", keys: "?", then: "help screen", quit: "\u{1b}q")]
let open = apps.map { a in (a, run("PS1=; echo before; \(a.command); echo after", cols: 90, rows: 20)) }   // side by side
for (a, s) in open { check(until(8) { s.all.contains(a.shows) }, "\(a.command) draws: \(s.all.prefix(300))"); s.send(a.keys) }
for (a, s) in open { check(until(8) { s.all.contains(a.then) }, "\(a.command) after its keys: \(s.all.prefix(300))"); s.resize(cols: 60, rows: 12) }
_ = until(0.4) { false }
for (a, s) in open { s.send(String(a.quit.prefix(1))) }
_ = until(1.2) { false }
// Said again each second: a busy Mac may be slow to read the first one.
for _ in 0..<8 where open.contains(where: { $0.1.ended == nil }) {
    for (a, s) in open where s.ended == nil { s.send(String(a.quit.dropFirst())) }
    _ = until(1) { open.allSatisfy { $0.1.ended != nil } }
}
for (a, s) in open { check(until(5) { s.ended != nil } && s.all.contains("after") && !s.with { $0.isAlternate }, "\(a.command) gives the screen back: \(s.all.suffix(200))"); s.close() }
try? FileManager.default.removeItem(atPath: sample)

// The history with the shells of macOS as they really draw their line.
for (name, launch) in [("bash", "exec bash --norc --noprofile -i"), ("zsh", "exec zsh -f -i")] {
    let s = run("HISTFILE=; export HISTFILE; export PS1='me@web-1:~$ '; \(launch)", cols: 60, rows: 20)
    var ran: [String] = []
    s.onRan = { ran.append($0) }; s.records = true
    func shown(_ t: String) -> Bool { until(5) { s.all.contains(t) } }
    func prompt() { check(until(5) { s.with { c in c.x == 12 } }, "\(name) asks: \(s.all.suffix(200))") }
    func type(_ t: String) { for k in t { s.send(String(k)); _ = until(0.004) { false } } }
    prompt(); type("echo one\r"); check(until { ran == ["echo one"] }, "\(name): \(ran)")
    prompt(); type("echo two-\("long word ".dropLast(1))-that-goes-on-over-the-edge-of-the-screen-and-on\r"); check(until { ran.count == 2 } && ran.last!.hasSuffix("and-on"), "\(name), wrapped: \(ran)")
    prompt(); s.send("\u{1b}[A"); _ = until(0.2) { false }; s.send("\u{1b}[A"); _ = until(0.2) { false }; s.send("\r"); check(until { ran.count == 3 } && ran.last == "echo one", "\(name), up-arrow: \(ran)")
    prompt(); s.send("\u{12}"); _ = until(0.2) { false }; type("two"); _ = until(0.3) { false }; s.send("\r"); check(until { ran.count == 4 } && ran.last!.hasPrefix("echo two-"), "\(name), Ctrl-R: \(ran)")
    prompt(); type("sleep 7"); s.send("\u{3}"); _ = until(0.3) { false }
    prompt(); type("read -s x; echo got\r"); check(until { ran.count == 5 }, "\(name), read: \(ran)"); _ = until(0.3) { false }
    type("hunter2\r"); check(shown("got"), "\(name) read it"); _ = until(0.2) { false }
    prompt(); type(" echo quiet\r"); _ = until(0.3) { false }
    prompt(); s.paste("echo p1\necho p2\n"); _ = until(0.5) { false }; if s.with({ $0.x }) != 12 { s.send("\r") }; _ = until(0.4) { false }
    check(!ran.contains { $0.contains("hunter2") || $0.contains("quiet") || $0.contains("sleep") } && !ran.isEmpty, "\(name), nothing it should not have: \(ran)")
    type("exit\r"); check(until(5) { s.ended != nil }, "\(name) ends"); s.close()
    check(ran.last == "exit" && ran.dropLast().last != "exit", "\(name), once each: \(ran)")
}

print(failures == 0 ? "OK — \(checks) terminal process checks passed" : "\(failures)/\(checks) terminal process checks FAILED")
exit(failures == 0 ? 0 : 1)
