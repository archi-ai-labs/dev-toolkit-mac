import AppKit

// Tests for the terminal's core (Term/): what bytes do to the screen, the lines above it, limits, and the log commands.
// No process, no window. Random input is seeded, so a failure comes back.

var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: @autoclosure () -> String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m())") }
}
let esc = "\u{1b}"

extension TermCore {
    func feed(_ s: String) { feed(Array(s.utf8)) }
    func cells(_ row: Int) -> (cells: [TermCell], wraps: Bool) {
        var out = [TermCell](repeating: TermCell(), count: cols), wraps = false
        read(row: row, into: &out, wraps: &wraps)
        return (out, wraps)
    }
    func text(_ row: Int, trim: Bool = true) -> String {
        var s = String.UnicodeScalarView()
        for c in cells(row).cells where c.flags & (TermFlag.tail | TermFlag.spacer) == 0 {
            s.append(Unicode.Scalar(c.ch)!); for m in marks.list(c.marks) { s.append(Unicode.Scalar(m)!) }
        }
        var t = String(s)
        if trim { while t.hasSuffix(" ") { t.removeLast() } }
        return t
    }
    /// The screen, rows joined with |, blank ones at the end left out.
    var screen: String {
        var r = (0..<rows).map { text(screenTop + $0) }
        while r.count > 1, r.last == "" { r.removeLast() }
        return r.joined(separator: "|")
    }
    /// Every line from the oldest on, rows of one line joined.
    var all: [String] {
        var out: [String] = [], now = ""
        for r in firstRow..<(screenTop + rows) { let w = cells(r).wraps; now += text(r, trim: !w); if !w { out.append(now); now = "" } }
        while out.last == "" { out.removeLast() }
        return out
    }
    func style(_ x: Int, _ y: Int) -> TermCell { cells(screenTop + y).cells[x] }
}
func term(_ cols: Int = 10, _ rows: Int = 4, _ s: String = "", limit: Int = 10_000) -> TermCore {
    let t = TermCore(cols: cols, rows: rows, limit: limit); t.feed(s); return t
}

// Text and moving about.
check(term(10, 4, "hi\r\nthere").screen == "hi|there", "two lines")
check(term(10, 4, "abc\u{8}X").screen == "abX", "backspace moves only")
check(term(10, 4, "a\tb").screen == "a       b", "tab")
check(term(10, 4, "\(esc)[2;3Hx\(esc)[Hy").screen == "y|  x", "cursor position")
check(term(10, 4, "abc\(esc)[2Dx").screen == "axc", "left")
check(term(10, 4, "\(esc)[3BX\(esc)[2AY").screen == "| Y||X", "down and up")
check(term(10, 4, "abcdef\(esc)[3G\(esc)[K").screen == "ab", "erase to the end")
check(term(10, 4, "abcdef\(esc)[3G\(esc)[1K").screen == "   def", "erase from the start")
check(term(10, 4, "abcdef\(esc)[2G\(esc)[2P").screen == "adef", "delete characters")
check(term(10, 4, "abcdef\(esc)[2G\(esc)[2@").screen == "a  bcdef", "insert characters")
check(term(10, 4, "abcdef\(esc)[2G\(esc)[2X").screen == "a  def", "blank characters")
check(term(10, 4, "a\r\nb\r\nc\(esc)[2;1H\(esc)[L").screen == "a||b|c", "insert a line")
check(term(10, 4, "a\r\nb\r\nc\(esc)[1;1H\(esc)[M").screen == "b|c", "delete a line")
check(term(10, 4, "a\r\nb\(esc)[2J").screen == "", "clear")
check(term(10, 4, "ab\(esc)[3b").screen == "abbbb", "repeat")
check(term(10, 4, "abc\(esc)[4h\(esc)[1GX\(esc)[4lY").screen == "XYbc", "insert mode")
check(term(10, 4, "\(esc)7ab\(esc)8X").screen == "Xb", "save and restore")
check(term(10, 4, "\(esc)(0lqk\(esc)(Bq").screen == "┌─┐q", "line drawing")
check(term(10, 4, "\(esc)#8").screen == Array(repeating: "EEEEEEEEEE", count: 4).joined(separator: "|"), "alignment test")

// The end of a row.
var t = term(5, 3, "abcde")
check(t.pending && t.x == 4 && t.screen == "abcde", "waits at the last column")
t.feed("f"); check(t.screen == "abcde|f" && t.cells(t.screenTop).wraps, "then goes on below, as one line")
t = term(5, 3, "abcde\r\nf"); check(t.screen == "abcde|f" && !t.cells(t.screenTop).wraps, "a new line there is no blank one")
check(term(5, 3, "\(esc)[?7labcdefgh").screen == "abcdh", "no wrapping")

// Scroll regions.
t = term(5, 4, "1\r\n2\r\n3\r\n4\(esc)[2;3r\(esc)[3;1H\nX")
check(t.screen == "1|3|X|4" && t.history.count == 0, "only the region moves: \(t.screen)")
t.feed("\(esc)[2;1H\(esc)M"); check(t.screen == "1||3|4", "and back: \(t.screen)")
t = term(5, 4, "\(esc)[2;4r\(esc)[?6h\(esc)[1;1HA"); check(t.screen == "|A", "origin mode")

// Colours.
t = term(20, 2, "\(esc)[1;31ma\(esc)[38;5;200mb\(esc)[48;2;1;2;3mc\(esc)[0md\(esc)[38:2::9:8:7me\(esc)[38:5:9mf\(esc)[4:3mg\(esc)[4:0mh\(esc)[97mi")
check(t.style(0, 0).fg == TermColour.palette | 1 && t.style(0, 0).flags == TermFlag.bold, "red and bold")
check(t.style(1, 0).fg == TermColour.palette | 200, "256 colours")
check(t.style(2, 0).bg == TermColour.rgb | 0x010203, "true colour")
check(t.style(3, 0) == TermCell(ch: 100), "reset")
check(t.style(4, 0).fg == TermColour.rgb | 0x090807 && t.style(5, 0).fg == TermColour.palette | 9, "colon forms")
check(t.style(6, 0).flags & TermFlag.underline != 0 && t.style(7, 0).flags & TermFlag.underline == 0, "underline styles")
check(t.style(8, 0).fg == TermColour.palette | 15, "bright")
t = term(4, 2, "\(esc)[41m\(esc)[K"); check(t.style(3, 0).bg == TermColour.palette | 1, "erasing keeps the ground's colour")
t = term(20, 2, "\(esc)[38;5m\(esc)[38m\(esc)[38;2;1mx"); check(t.screen == "x", "colours cut short")

// Wide characters, marks, Vietnamese.
t = term(6, 3, "a日本b"); check(t.screen == "a日本b" && t.x == 5 && t.y == 0 && t.pending, "wide")
t.feed("\(esc)[3GX"); check(t.screen == "a X本b" || t.screen == "a X", "half a wide character is blank: \(t.screen)")
t = term(4, 3, "abc日"); check(t.screen == "abc|日" && t.all == ["abc日"], "a wide one that does not fit goes below, still one line")
check(term(20, 2, "Tiếng Việt lỗi").screen == "Tiếng Việt lỗi", "Vietnamese")
t = term(20, 2, "Tiếng Việt".decomposedStringWithCanonicalMapping); check(t.screen.unicodeScalars.count == 10 && t.x == 10, "letters spelled apart are put together")
t = term(20, 2, "x\u{0301}\u{0323}"); check(t.x == 1 && t.style(0, 0).marks != 0, "marks without a character of their own")
t = term(20, 2, "a" + String(repeating: "\u{0301}", count: 5000)); check(t.x == 1, "marks without end")
check(term(20, 2, "👍ok").screen == "👍ok", "emoji")

// Bytes that are not UTF-8.
t = term(); t.feed([0x61, 0xC3, 0x62]); check(t.screen == "a\u{FFFD}b", "cut short")
t = term(); t.feed([0xE1, 0xBB]); t.feed([0x87]); check(t.screen == "ệ", "split between two reads")
t = term(); t.feed([0xC0, 0xAF, 0xED, 0xA0, 0x80, 0xF5]); check(t.screen.unicodeScalars.allSatisfy { $0.value == 0xFFFD }, "never a surrogate or a slash in disguise")

// What a server may not do.
var said = ""
t = term(20, 3); t.reply = { said += $0 }
t.feed("\(esc)]52;c;c2VjcmV0\u{7}\(esc)]8;;http://x\u{7}link\(esc)]8;;\u{7}")
check(t.screen == "link" && said == "", "no clipboard, no links, no answer")
t.feed("\(esc)]0;a\u{1}b\nc\u{202e}\u{7}"); check(t.title == "abc", "title without control characters: \(t.title.debugDescription)")
t.feed("\(esc)]2;" + String(repeating: "x", count: 5000) + "\u{7}y"); check(t.title == "abc" && t.screen == "linky", "a title without end is left out")
t.feed("\(esc)[21t\(esc)P$qm\(esc)\\\(esc)P+q544e\(esc)\\"); check(said == "" && t.screen == "linky", "the title is never sent back")
t.feed("\(esc)[6n\(esc)[5n\(esc)[c"); check(said == "\(esc)[1;6R\(esc)[0n\(esc)[?62;22c", "fixed answers")
t = term(20, 3, "\(esc)[999999999999999999999B\(esc)[99999999C*"); check(t.x == 19 && t.y == 2, "large numbers")
t = term(20, 3, "\(esc)[" + String(repeating: "1;", count: 500) + "mz"); check(t.screen == "z", "too many numbers")
t = term(20, 3, "\(esc)[99999S\(esc)[99999T\(esc)[99999Lx\(esc)[99999b"); check(t.history.count < 100, "large counts stop at the screen")
t = term(20, 3, "\(esc)_secret\(esc)\\\(esc)^x\(esc)\\\(esc)Xy\(esc)\\ok"); check(t.screen == "ok", "strings for others are read past")
t = term(20, 3, "\(esc)[?9999h\(esc)[=5u\(esc)[>1u\(esc)[1$z\(esc)%Gok"); check(t.screen == "ok", "unknown ones: \(t.screen)")

// The other screen.
t = term(10, 3, "shell\(esc)[?1049h\(esc)[Hvim"); check(t.screen == "vim" && t.isAlternate && t.firstRow == t.screenTop, "other screen")
t.feed("\r\n1\r\n2\r\n3\r\n4"); check(t.history.count == 0, "nothing of it is kept")
t.feed("\(esc)[?1049l"); check(t.screen == "shell" && t.x == 5 && !t.isAlternate, "and back")
t = term(10, 3, "\(esc)[?2004h\(esc)[?1h"); check(t.bracketedPaste && t.cursorKeys, "modes")
check(TermSession.pasted("a\r\nb\u{1b}[201~c\u{3}", bracketed: true) == Array("\(esc)[200~a\rb[201~c\(esc)[201~".utf8), "a paste cannot end itself")

// Lines above the screen.
t = term(20, 3, limit: 100)
for i in 0..<1000 { t.feed("line \(i)\r\n") }
check(t.history.count == 100 && t.all.first == "line 898" && t.all.last == "line 999", "the limit: \(t.history.count) \(t.all.first ?? "") \(t.all.last ?? "")")
t.feed("\(esc)[3J"); check(t.history.count == 0 && t.screen == "line 998|line 999", "clearing them")
let long = TermCore(cols: 80, rows: 5, limit: 10_000, bytesLimit: 1 << 20)
let json = "{" + (0..<700).map { "\"k\($0)\":\($0)" }.joined(separator: ",") + "}"
for _ in 0..<2000 { long.feed(json + "\r\n") }
check(long.history.footprint < 3 << 20, "long lines stay under the size limit: \(long.history.footprint)")
check(long.all[1] == json, "and are whole")
let endless = TermCore(cols: 80, rows: 5, limit: 50)
for _ in 0..<3000 { endless.feed(String(repeating: "x", count: 1000)) }
check(endless.history.count == 50 && endless.history.footprint < 4 << 20, "a line without end: \(endless.history.footprint)")

// Memory is flat once full.
let flat = TermCore(cols: 130, rows: 40, limit: 2000)
func pour(_ n: Int) { for i in 0..<n { flat.feed("\(esc)[90m2026-01-01T00:00:00Z\(esc)[0m \(esc)[32mINFO\(esc)[0m request \(i) served in 12 ms by worker\r\n") } }
pour(3000); let full = flat.history.footprint; pour(20000)
check(flat.history.footprint <= full + TermHistory.pageSize * 2, "flat: \(full) then \(flat.history.footprint)")

// A new size keeps every line.
var rng = SystemRandomNumberGenerator()
struct Seeded: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }
var rand = Seeded(s: 0x9E3779B97F4A7C15)
let alphabet = Array("abc xyz 012 ệ日👍")
for round in 0..<200 {
    let t = TermCore(cols: Int.random(in: 4...60, using: &rand), rows: Int.random(in: 1...12, using: &rand))
    var lines: [String] = []
    for i in 0..<Int.random(in: 1...60, using: &rand) {
        var s = "\(i)" + String((0..<Int.random(in: 0...90, using: &rand)).map { _ in alphabet.randomElement(using: &rand)! })
        while s.hasSuffix(" ") { s.removeLast() }
        lines.append(s)
        t.feed((i == 0 ? "" : "\r\n") + s)
        if Int.random(in: 0..<8, using: &rand) == 0 { t.resize(cols: Int.random(in: 4...60, using: &rand), rows: Int.random(in: 1...12, using: &rand)) }
    }
    for _ in 0..<4 { t.resize(cols: Int.random(in: 4...60, using: &rand), rows: Int.random(in: 1...12, using: &rand)) }
    let got = t.all, bad = zip(got, lines).first { $0 != $1 }
    check(got == lines, "round \(round): lines after new sizes: \(got.count) of \(lines.count), \(bad.map { "\($0.0) for \($0.1)" } ?? "")")
    t.feed("!"); check(t.all.last == lines.last! + "!", "round \(round): the cursor is still at the end")
    if failures > 5 { break }
}
t = term(80, 3); let big = String(repeating: "0123456789", count: 5000); t.feed(big + "\r\nend"); t.resize(cols: 33, rows: 3)
check(t.all == [big, "end"], "a line kept in several parts is whole at a new width")
t = term(10, 3, "1\r\n2\r\n3\r\n4\r\n5"); t.resize(cols: 10, rows: 5); check(t.screen == "1|2|3|4|5" && t.history.count == 0, "taller: lines come back down")
t = term(10, 5, "1\r\n2"); t.resize(cols: 10, rows: 2); check(t.screen == "1|2" && t.history.count == 0, "shorter: blank rows go first")

// The same bytes give the same screen however they are split, and nothing breaks the terminal.
func same(_ a: TermCore, _ b: TermCore) -> Bool {
    guard a.x == b.x, a.y == b.y, a.pending == b.pending, a.title == b.title, a.isAlternate == b.isAlternate, a.screenTop == b.screenTop, a.firstRow == b.firstRow else { return false }
    return (a.firstRow..<(a.screenTop + a.rows)).allSatisfy { let p = a.cells($0), q = b.cells($0); return p.wraps == q.wraps && zip(p.cells, q.cells).allSatisfy { x, y in x.ch == y.ch && x.sameStyle(y) && x.flags == y.flags && a.marks.list(x.marks) == b.marks.list(y.marks) } }
}
let pieces = ["\(esc)[", "\(esc)]0;", "\u{7}", "\(esc)\\", ";", ":", "?", "m", "H", "J", "K", "r", "L", "M", "P", "@", "S", "T", "h", "l", "1049", "7", "38;5;", "48;2;", "0", "3", "12", "\r", "\n", "\t", "\u{8}",
              "ệ", "日", "👍", "\u{301}", "hello world", "\(esc)M", "\(esc)D", "\(esc)7", "\(esc)8", "\(esc)(0", "\(esc)(B", "\(esc)P", "\(esc)c", "b", "g", "X", "n", " "]
for round in 0..<400 {
    var bytes: [UInt8] = []
    for _ in 0..<Int.random(in: 10...400, using: &rand) {
        if Int.random(in: 0..<6, using: &rand) == 0 { bytes += (0..<Int.random(in: 1...6, using: &rand)).map { _ in UInt8.random(in: 0...255, using: &rand) } } else { bytes += Array(pieces.randomElement(using: &rand)!.utf8) }
    }
    let c = Int.random(in: 2...40, using: &rand), r = Int.random(in: 1...10, using: &rand)
    let whole = TermCore(cols: c, rows: r, limit: 50), split = TermCore(cols: c, rows: r, limit: 50)
    whole.feed(bytes)
    var i = 0
    while i < bytes.count { let n = min(bytes.count - i, Int.random(in: 1...7, using: &rand)); split.feed(Array(bytes[i..<i + n])); i += n }
    check(same(whole, split), "round \(round): split input differs")
    check(whole.x >= 0 && whole.x < c && whole.y >= 0 && whole.y < r, "round \(round): cursor on the screen")
    whole.resize(cols: Int.random(in: 2...40, using: &rand), rows: Int.random(in: 1...10, using: &rand))
    whole.feed(bytes)
    check(whole.x >= 0 && whole.x < whole.cols && whole.y >= 0 && whole.y < whole.rows, "round \(round): and after a new size")
    if failures > 5 { break }
}

// Finding.
let s = TermSession(.local, TermLaunch(path: "/usr/bin/true", arguments: [], environment: [:]), cols: 10, rows: 3)
s.with { $0.feed("một Lỗi\r\nerror 1234 ERROR here\r\nđơn\r\nx") }
check(s.find("loi").count == 1 && s.find("Lỗi").count == 1 && s.find("lổi").isEmpty, "accents only when typed")
check(s.find("don").count == 1, "đ is a d too")
let hits = s.find("error"); check(hits.count == 2 && hits[0].from.row < hits[1].from.row, "case, oldest first")
check(s.text(hits[1]) == "ERROR", "across two rows: \(hits[1])")
check(s.text(TermSelection(from: TermSpot(row: 0, col: 0), to: TermSpot(row: 99, col: 10))) .hasPrefix("một Lỗi\nerror 1234 ERROR here\nđơn\nx"), "copy joins the rows of a line")

// Servers and log commands.
let conf = SSHHosts.parse("# c\nHost web db-1 *.example !no\n  HostName 192.0.2.1\nhost=api\nHost \"two words\" -oProxyCommand=x $(id)\nInclude conf.d/* ~/more\nMatch host x\n")
check(conf.hosts == ["web", "db-1", "api"] && conf.includes == ["conf.d/*", "~/more"], "names only: \(conf)")
check(TermLaunch.server("-oProxyCommand=id") == nil && TermLaunch.server("a b") == nil && TermLaunch.server("a;b") == nil && TermLaunch.server("") == nil, "a name is only a name")
check(TermLaunch.server("web")?.arguments.last?.contains("web") == true, "ssh")
let env = TermLaunch.environment(["HOME": "/h", "SECRET_KEY": "x", "MallocSpaceEfficient": "1", "SSH_AUTH_SOCK": "/s"])
check(env["SECRET_KEY"] == nil && env["MallocSpaceEfficient"] == nil && env["SSH_AUTH_SOCK"] == "/s" && env["TERM"] == "xterm-256color", "only what a shell needs")
check(LogCommand(source: .docker, name: "api").text == "docker logs --tail 200 -f 'api' 2>&1", "docker")
check(LogCommand(source: .pm2, name: "api", lastLines: false).text == "pm2 logs 'api' --raw --lines 0", "pm2")
check(LogCommand(source: .journal, name: "nginx", errorsOnly: true).text == "journalctl -u 'nginx' -n 200 -f --no-pager -o short-iso 2>&1 | grep --line-buffered -iE '\(LogCommand.errors)'", "journal, errors only")
check(LogCommand(source: .file, name: "~/logs/a b.log").text == "tail -n 200 -F ~/'logs/a b.log'", "file in the home folder")
check(LogCommand(source: .file, name: "a'; rm -rf / #").text == "tail -n 200 -F 'a'\\''; rm -rf / #'", "quoted")
check(LogCommand(source: .docker, name: "a\nb").text == nil && LogCommand(source: .docker, name: "--help").text == nil && LogCommand(source: .docker, name: " ").text == nil, "refused")

// Servers saved in the app: only words that belong on ssh's command line get there.
var own = TermServer(name: "Shop", address: "203.0.113.10", user: "deploy", port: "2222", key: "~/.ssh/shop key")
check(own.arguments == ["-p", "2222", "-i", NSHomeDirectory() + "/.ssh/shop key", "-o", "IdentitiesOnly=yes", "--", "deploy@203.0.113.10"], "ssh's words: \(own.arguments ?? [])")
check(TermLaunch.server(own)?.arguments.last?.hasSuffix("'IdentitiesOnly=yes' '--' 'deploy@203.0.113.10'") == true, "quoted for the shell")
check(TermServer(name: "a", address: "web").arguments == ["--", "web"], "the least there is")
check(TermServer(name: " a ", address: " root@web ").tidied.arguments == ["--", "root@web"] && TermServer(name: "a", address: "x@web", user: "me").tidied.problem() == .address, "user in the address")
check(own.place == "deploy@203.0.113.10:2222" && TermServer(name: "a", address: "2001:db8::1", port: "22").place == "[2001:db8::1]:22", "to read")
func wrong(_ change: (inout TermServer) -> Void) -> TermServer.Problem? { var s = own; change(&s); return s.problem() }
for bad in ["-oProxyCommand=id", "a b", "a;b", "$(id)", "a/b", "a'b", "a\nb", "%h", String(repeating: "a", count: 300)] {
    check(wrong { $0.address = bad } == .address && wrong { $0.user = bad } == .user, "refused: \(bad)")
}
for bad in ["0", "65536", "-1", "2 2", "x", "99999999999999999999", "٢"] { check(wrong { $0.port = bad } == .port, "port \(bad)") }
for bad in ["key", "-i", "~/k%h", "/k$HOME", "/a\nb", "/a\"b", "/a\\b"] { check(wrong { $0.key = bad } == .key, "key \(bad)") }
check(wrong { $0.name = "" } == .noName && wrong { $0.address = "" } == .noAddress && wrong { $0.name = "a\tb" } == .name, "missing")
check(own.problem(among: [own]) == nil && own.problem(among: [TermServer(name: "SHOP", address: "x")]) == .taken, "one name each")

check(TermCommand(text: "ls").problem == nil && TermCommand(text: "a\rb").problem == .control && TermCommand(text: "a\u{1b}").problem == .control && TermCommand(text: "a\u{2028}b").problem == .control && TermCommand().problem == .empty, "commands")
check(TermCommand(text: " docker ps \n").tidied.title == "docker ps", "its own name")

// A click types and never runs, also for what was saved to run at once by an earlier version.
do {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("term-runs-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    let file = home.appendingPathComponent("terminal.json")
    try Data(#"{"version":1,"servers":[],"groups":[],"recent":[],"commands":[{"id":"a","name":"Log","text":"tail -f x","group":"G","runs":true},{"id":"b","name":"","text":"cd ","group":"","runs":false}]}"#.utf8).write(to: file)
    let old = TermStore(folder: home)
    check(!old.isLocked && old.commands.map(\.text) == ["tail -f x", "cd "] && old.commands[0].name == "Log" && old.commands[0].group == "G", "saved to run at once: still there, whole")
    check(old.commands.map(\.typed) == ["tail -f x", "cd "], "a click types it without a Return")
    try old.put(old.commands[0])
    let kept = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
    check((kept?["commands"] as? [[String: Any]])?.map { $0["runs"] as? Bool } == [false, false], "an earlier version put back reads the file and runs nothing")
} catch { check(false, "\(error)") }
check(["a\r", "a\nb", "\u{3}", "a\u{1b}[A", "\u{85}"].allSatisfy { TermCommand(text: $0).typed.isEmpty }, "a click presses no key")

// Run is only for a command with nothing left to type, and it is the whole line.
for t in ["ls", "docker ps -a", "echo 'a b' | wc -l", "sort <in >out", "cat <a.txt", "a && b", "echo … done".replacingOccurrences(of: "…", with: "..")] {
    check(TermCommand(text: t).run == "\u{15}" + t + "\r", "can be run: \(t)")
}
for t in ["", "docker logs -f ", "ssh …", "docker exec -it <name> sh", "ssh deploy@<host>", "curl /<tên file>", "ls |", "make &&", "echo \\", "a\nb", "a\rb"] { check(TermCommand(text: t).run == nil, "cannot be run: \(t.debugDescription)") }
for r in TermRecipe.all { check((r.command.run != nil) == r.asks.isEmpty, "run only when nothing is asked for: \(r.text)") }

// The groups of commands: there from when they are made until they are removed.
do {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("term-folders-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    let file = home.appendingPathComponent("terminal.json")
    // Of 1.36: the groups are those the commands name, and an untidy one written by hand does not lock the file.
    try Data(#"{"version":1,"servers":[],"groups":[],"recent":[],"commands":[{"id":"a","name":"","text":"ls","group":"Tệp","runs":true},{"id":"b","name":"","text":"df","group":" Đĩa","runs":false},{"id":"c","name":"","text":"w","group":"","runs":false}]}"#.utf8).write(to: file)
    let st = TermStore(folder: home)
    check(Set(st.folders) == ["Tệp", " Đĩa"] && !st.isLocked, "groups of an earlier file: \(st.folders)")
    try st.put(TermCommand(id: "e", text: "id", group: "Trống")); try st.remove(command: "e"); try st.remove(command: "a")
    var again = TermStore(folder: home)
    check(Set(again.folders) == ["Tệp", " Đĩa", "Trống"] && !again.isLocked, "an empty group stays, also when its last command went")
    try again.put(TermCommand(id: "d", text: "du", group: "Mới"))
    check(again.folders.contains("Mới"), "a command's new group is made")
    try again.rename(folder: "Mới", to: "Khác")
    check(again.folders.contains("Khác") && !again.folders.contains("Mới") && again.commands.first { $0.id == "d" }?.group == "Khác", "renamed with its commands")
    try again.remove(folder: "Khác")
    again = TermStore(folder: home)
    check(!again.folders.contains("Khác") && again.commands.count == 3 && again.commands.first { $0.id == "d" }?.group == "", "removed: its commands stay, in no group")
    try Data(#"{"version":1,"servers":[],"groups":[],"recent":[],"commands":[],"folders":["ok","a\u0007b"]}"#.utf8).write(to: file)
    check(TermStore(folder: home).isLocked, "a name that cannot be used is not dropped from the file")
    let locked = TermStore(folder: home)
    check((try? locked.follow(commands: [TermCommand(id: "x", text: "ls")])) == nil && locked.isLocked, "what the other Mac has is not written over a file that cannot be read")
    // From the other Mac of a pair (Sync/): in one save, and the key of a server stays this Mac's own.
    try FileManager.default.removeItem(at: file)
    let two = TermStore(folder: home)
    try two.follow(servers: [TermServer(id: "s", name: "Web", address: "web.example", user: "me", key: "/their/key")], commands: [TermCommand(id: "x", text: "ls", group: "Tệp"), TermCommand(id: "y", text: "a\u{7}b")], folders: ["Tệp", "a\u{7}b"])
    check(two.servers.first?.key == "" && two.commands.map(\.id) == ["x"] && two.folders == ["Tệp"], "taken, without their key and without what will not do")
    var mine = two.servers[0]; mine.key = "~/.ssh/mine"; try two.put(mine)
    try two.follow(servers: [TermServer(id: "s", name: "Web 2", address: "web.example", user: "me")], without: ["command.x"], withoutFolders: ["Tệp"])
    let after = TermStore(folder: home)
    check(after.servers.first?.name == "Web 2" && after.servers.first?.key == "~/.ssh/mine", "a renamed server keeps the key it has here")
    check(after.commands.isEmpty && after.folders.isEmpty && !after.isLocked, "and what was removed there goes")
} catch { check(false, "\(error)") }
do {
    let all = ["Docker", "Dự án", "Git", "Kho đồ án"]
    func offers(_ t: String, _ c: String = "") -> [TermFolder.Offer] { TermFolder.offers(t, all, command: c) }
    func pick(_ s: String, _ h: Bool = false) -> TermFolder.Offer { .pick(s, hint: h) }
    check(offers("") == all.map { pick($0) }, "nothing typed: all of them")
    check(offers("", "sudo docker compose up -d") == [pick("Docker", true), pick("Dự án"), pick("Git"), pick("Kho đồ án")], "the one the command belongs to comes first")
    check(offers("du an") == [pick("Dự án"), .make("du an")] && offers("DO") == [pick("Docker"), pick("Kho đồ án"), .make("DO")], "found without marks or capitals, first those that begin with it: \(offers("DO"))")
    check(offers("docker") == [pick("Docker")] && offers(" dự án ") == [pick("Dự án")], "nothing to make when it is there")
    check(offers("Mới") == [.make("Mới")] && offers(String(repeating: "x", count: 41)).isEmpty, "a new one")
    check(TermFolder.settled("docker ", all) == "Docker" && TermFolder.settled("du an", all) == "du an" && TermFolder.settled(" ", all) == "", "typed whole it is the one that is there")
    check(["git pull", "/usr/bin/git status", "GIT_DIR=x git log"].allSatisfy { TermFolder.hint($0, all) == "Git" } && ["", "gitk", "echo git", "-x", "./docker.sh"].allSatisfy { TermFolder.hint($0, all) == nil }, "a hint only when it is plain")
    check(TermFolder.problem("docker", among: all) == .taken && TermFolder.problem("docker", among: all, old: "Docker") == nil && TermFolder.problem("  ", among: all) == .empty && TermFolder.problem("Du an", among: all) == nil, "names of groups")
    var f = TermFolds(shut: ["commands/a", "commands/b"]); f.rename("commands/a", to: "commands/b"); check(f.shut == ["commands/b"], "folded as it was, by its new name"); f.forget("commands/b"); check(f.shut.isEmpty, "forgotten")
}

// What is removed comes back whole, into the file as it is by then.
do {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("term-undo-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: home) }
    let st = TermStore(folder: home), saved = { TermStore(folder: home) }
    for i in ["a", "b", "c", "d"] { try st.put(TermServer(id: i, name: "S" + i, address: "203.0.113.1")) }
    for (i, g) in [("1", "X"), ("2", "X"), ("3", "Y"), ("4", "")] { try st.put(TermCommand(id: i, name: "", text: "cmd" + i, group: g)) }
    for i in ["p", "q", "r"] { try st.put(TermGroup(id: i, name: "G" + i, places: ["saved:a", "saved:b"])) }
    let servers = st.servers, commands = st.commands, groups = st.groups, folders = Set(st.folders)
    func whole() -> Bool { let s = saved(); return s.servers == servers && s.commands == commands && s.groups == groups && Set(s.folders) == folders }
    for i in ["a", "b", "d"] { let g = try st.remove(server: i)!; check(saved().servers.count == 3, "removed"); try st.restore(g); check(whole(), "server \(i): its place, and the groups are as they were") }
    for i in ["1", "3", "4"] { let g = try st.remove(command: i)!; try st.restore(g); check(whole(), "command \(i): its place and its group") }
    for i in ["p", "q", "r"] { let g = try st.remove(group: i)!; try st.restore(g); check(whole(), "group \(i): its place") }
    do { let g = try st.remove(folder: "X")!; check(st.commands.allSatisfy { $0.group != "X" }, "its commands stay"); try st.restore(g); check(whole(), "a group of commands with all that was in it") }
    // Two in a row, the later one first; and the other way round.
    var one = try st.remove(server: "b")!, two = try st.remove(server: "c")!
    try st.restore(two); try st.restore(one); check(whole(), "two in a row")
    one = try st.remove(command: "1")!; two = try st.remove(command: "2")!
    try st.restore(two); try st.restore(one); check(whole(), "the first two: \(st.commands.map(\.id))")
    try st.restore(two); check(whole(), "twice is once")
    // After other changes: those stay.
    one = try st.remove(command: "2")!; try st.rename(folder: "X", to: "Z"); try st.put(TermCommand(id: "5", name: "", text: "new", group: ""))
    try st.restore(one); check(st.commands.map(\.id) == ["1", "2", "3", "4", "5"] && st.commands[1].group == "Z" && !st.folders.contains("X"), "its group has another name by now")
    one = try st.remove(folder: "Z")!; var moved = st.commands[0]; moved.group = "Y"; try st.put(moved)
    try st.restore(one); check(st.commands[0].group == "Y" && st.commands[1].group == "Z", "a command that was put elsewhere meanwhile stays there")
    one = try st.remove(command: "3")!; _ = try st.remove(folder: "Y"); try st.restore(one); check(st.folders.contains("Y") && st.commands.first { $0.id == "3" }?.group == "Y", "its group went too: it is there again")
    one = try st.remove(server: "b")!; _ = try st.remove(server: "a"); try st.restore(one); check(st.servers.map(\.id) == ["b", "c", "d"] && st.groups[0].names?["saved:b"] == nil && st.groups[0].names?["saved:a"] == "Sa", "the one before it is gone: \(st.servers.map(\.id))")
    one = try st.remove(server: "b")!; var g = st.groups[0]; g.name = "Other"; try st.put(g); try st.restore(one); check(st.groups[0].name == "Other" && st.groups[0].places == ["saved:a", "saved:b"], "a group that was changed keeps its change")
    let none = [try st.remove(server: "no"), try st.remove(command: "no"), try st.remove(group: "no"), try st.remove(folder: "no")]
    check(none.allSatisfy { $0 == nil }, "nothing there, nothing to put back")
    // The history.
    let re = TermRecall(folder: home), t = Date()
    for i in 0..<5 { re.add("run \(i)", place: i == 2 ? "saved:c" : "local", name: "", at: t.addingTimeInterval(Double(i))) }
    let all = re.all, mid = all[2]
    re.remove(mid); re.restore([mid]); check(re.all == all, "a line of the history: its place by date")
    re.remove(all[1]); re.remove(all[3]); re.restore([all[3]]); re.restore([all[1]]); check(re.all == all, "two of them")
    re.clear(); check(re.all.isEmpty, "cleared"); re.restore(all); check(re.all == all, "all of it back")
    re.clear(); re.add("run 1", place: "local", name: "", at: t.addingTimeInterval(9)); re.add("new", place: "local", name: "", at: t.addingTimeInterval(10)); re.restore(all)
    check(re.all.map(\.text) == ["new", "run 1", "run 4", "run 3", "run 2", "run 0"] && re.all[1].times == 2, "what was run since stays, and one line for one command: \(re.all.map(\.text))")
    re.saveNow(); check(TermRecall(folder: home).all.map(\.text) == re.all.map(\.text), "and so it is saved")
}

// How wide the panel is.
do {
    typealias W = TermAsideWidth
    let name = "term-width-\(UUID().uuidString)", d = UserDefaults(suiteName: name)!
    defer { d.removePersistentDomain(forName: name) }
    check(W.saved(d) == W.usual, "the usual one at first")
    W.save(420, d); check(W.saved(d) == 420, "remembered"); W.save(9999, d); check(W.saved(d) == W.most, "not too wide"); W.save(3, d); check(W.saved(d) == W.least, "not too narrow")
    W.save(W.usual, d); check(d.object(forKey: "terminalPanelWidth") == nil, "the usual one is not written down")
    for bad in ["x", Double.nan, Double.infinity] as [Any] { d.set(bad, forKey: "terminalPanelWidth"); check((W.least...W.most).contains(W.saved(d)), "a bad one: \(bad)") }
    for room in stride(from: CGFloat(300), through: 2000, by: 7) { for chosen in [W.least, W.usual, 420, W.most] {
        let w = W(chosen: chosen, room: room)
        check(w.width <= chosen && w.width <= W.most && (!w.docks || w.width >= W.least && room - w.width >= W.beside) && w.docks == (room >= W.least + W.beside), "room \(room), chosen \(chosen): \(w)")
        check(w.docks || w.width <= room - 40, "over the page some of it still shows")
        check([-900, -3, 0, 5, 900].allSatisfy { let n = w.dragged(from: w.width, by: $0); return n <= w.limit && n <= W.most && (n >= W.least || n == w.limit) }, "dragged it stays inside")
    } }
    check(W(chosen: 560, room: 836).width == 356 && W(chosen: 560, room: 1500).width == 560, "a small window takes less, a large one gives it back")
}

// The file: kept private, put back whole, never overwritten when it cannot be read.
let fm = FileManager.default, folder = fm.temporaryDirectory.appendingPathComponent("term-store-\(UUID().uuidString)")
defer { try? fm.removeItem(at: folder) }
let store = TermStore(folder: folder)
check(store.servers.isEmpty && !store.isLocked && !fm.fileExists(atPath: folder.path), "nothing is written by looking")
var cmd = TermCommand(name: "Log", text: "tail -f 'a b'")
do {
    try store.put(own); try store.put(cmd); own.note = "ghi chú"; try store.put(own); cmd.text = "ls"; try store.put(cmd)
    let again = TermStore(folder: folder)
    check(again.servers == [own] && again.commands == [cmd], "saved and read again")
    let mode = try fm.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? Int
    check(mode == 0o600, "only for the person")
    try again.remove(server: own.id); try again.remove(command: cmd.id)
    check(TermStore(folder: folder).servers.isEmpty && TermStore(folder: folder).commands.isEmpty, "removed")
    for text in ["{ broken", #"{"version":2,"servers":[],"commands":[]}"#, #"{"version":1,"servers":[{"id":"1","name":"a","address":"-oProxyCommand=id","user":"","port":"","key":"","note":""}],"commands":[]}"#] {
        try Data(text.utf8).write(to: store.url)
        let locked = TermStore(folder: folder)
        check(locked.isLocked && locked.servers.isEmpty, "not usable: \(text)")
        check((try? locked.put(cmd)) == nil && (try? String(contentsOf: store.url, encoding: .utf8)) == text, "left as it is")
    }
} catch { check(false, "the file: \(error)") }
try? fm.createDirectory(at: folder.appendingPathComponent(".ssh"), withIntermediateDirectories: true)
for n in ["id_a", "id_a.pub", "config", "known_hosts", "lone.pub"] { fm.createFile(atPath: folder.path + "/.ssh/" + n, contents: nil) }
check(TermServer.keys(home: folder.path) == ["~/.ssh/id_a"], "keys by name")

// Other limits while a tab is open.
let kept = TermCore(cols: 40, rows: 5, limit: 100)
func count(_ n: Range<Int>) { for i in n { kept.feed("line \(i)\r\n") } }
count(0..<500); kept.history.setLimits(lines: 1000, bytes: 1 << 20); count(500..<900)
check(kept.history.count == 500 && kept.all.first == "line 396", "more room: \(kept.history.count) \(kept.all.first ?? "")")
count(900..<3000); check(kept.history.count == 1000 && kept.all.first == "line 1996", "full again: \(kept.all.first ?? "")")
let topRow = kept.screenTop
kept.history.setLimits(lines: 50, bytes: 1 << 20)
check(kept.history.count == 50 && kept.all.first == "line 2946" && kept.screenTop == topRow, "less room: the oldest go, rows keep their number")
count(3000..<3200); kept.resize(cols: 7, rows: 5)
check(kept.history.count == 50 && kept.all.contains("line 3199"), "and goes on")
let small = TermCore(cols: 200, rows: 5, limit: 200_000, bytesLimit: 8 << 20)
for i in 0..<100_000 { small.feed("\(i) " + String(repeating: "x", count: 150) + "\r\n") }
check(small.history.bytes <= 8 << 20 && small.history.footprint < 12 << 20, "the list of lines counts too: \(small.history.footprint)")
small.history.setLimits(lines: 200_000, bytes: 1 << 20)
check(small.history.bytes <= 1 << 20 && small.history.footprint < 2 << 20, "memory is given back: \(small.history.footprint)")
let prefs = UserDefaults(suiteName: "term-tests-\(getpid())")!
prefs.set(7, forKey: "terminalLines"); check(TermKeep.saved(prefs) == TermKeep(), "only the steps on offer")
TermKeep(lines: 200_000, megabytes: 256).save(prefs); check(TermKeep.saved(prefs) == TermKeep(lines: 200_000, megabytes: 256), "remembered")
prefs.removePersistentDomain(forName: "term-tests-\(getpid())")
t = term(20, 5, "a\r\nb\r\nc"); t.resize(cols: 5, rows: 2); check(t.linesCome == 2, "a new size brings no lines: \(t.linesCome)")
t.feed("\(esc)[?1049h\n\n\(esc)[?1049l\n"); check(t.linesCome == 3, "nor does a full-screen program: \(t.linesCome)")

// MARK: Several screens in one tab
do {
    for (w, h) in [(CGFloat(1040), CGFloat(570)), (632.0, 540.0), (380.0, 284.0), (1600.0, 960.0)] {
        for n in 1...TermTiling.most {
            let f = TermTiling.frames(n, in: CGSize(width: w, height: h), gap: 6), all = CGRect(x: 0, y: 0, width: w, height: h)
            check(f.count == n && f.allSatisfy { all.contains($0) && $0.width > 40 && $0.height > 40 }, "\(n) screens in \(w) x \(h): \(f)")
            check(!f.indices.contains { a in f.indices.contains { b in a < b && f[a].insetBy(dx: -2, dy: -2).intersects(f[b]) } }, "\(n) screens keep apart in \(w) x \(h)")
            check(f.last?.maxX == w && f.last?.maxY == h && f[0].origin == .zero, "\(n) screens reach the edges")
        }
    }
    check(TermTiling.columns(3, in: CGSize(width: 1300, height: 700)) == 3 && TermTiling.columns(2, in: CGSize(width: 860, height: 500)) == 2, "side by side while there is room")
    check(TermTiling.columns(16, in: CGSize(width: 1400, height: 900)) == 4 && TermTiling.columns(4, in: CGSize(width: 1040, height: 600)) == 2, "in rows when there are many")
    check(TermTiling.frames(0, in: .zero, gap: 6).isEmpty && TermTiling.columns(5, in: .zero) == 1, "no room at all")
    let f = TermTiling.frames(4, in: CGSize(width: 1000, height: 600), gap: 6)
    check(TermTiling.next(from: 0, dx: 1, dy: 0, in: f) == 1 && TermTiling.next(from: 0, dx: 0, dy: 1, in: f) == 2 && TermTiling.next(from: 3, dx: -1, dy: 0, in: f) == 2 && TermTiling.next(from: 1, dx: 0, dy: -1, in: f) == nil && TermTiling.next(from: 9, dx: 1, dy: 0, in: f) == nil, "the one beside it")

    func some(_ n: Int) -> [TermSession] { (0..<n).map { _ in TermSession(.local, TermLaunch(path: "/x", arguments: ["x"], environment: [:])) } }
    let s = some(4), t = TermSpace(.start)
    check(t.add([s[0]]) && t.body == .screens && t.current === s[0] && t.typists.count == 1, "a page becomes a screen")
    t.together = true
    check(!t.together && t.reach == 0, "nothing to type along with")
    check(t.add([s[1], s[2]], at: 0) && t.panes.map { p in s.firstIndex { $0 === p } } == [1, 2, 0] && t.current === s[1], "put in before it")
    t.together = true
    check(t.together && t.typists.count == 3 && t.typists[0] === s[1] && t.reach == 3, "all of them get what is typed")
    t.move(s[1], to: 3); check(t.panes.last === s[1] && t.current === s[1], "to the end")
    t.move(s[1], to: 0); check(t.panes.first === s[1] && t.focus == 0, "and back")
    t.move(s[3], to: 0); check(t.panes.count == 3, "one that is not here")
    t.focus(on: s[0]); t.take(s[1]); check(t.current === s[0] && t.together, "the keyboard stays where it was")
    t.take(s[0]); check(t.current === s[2] && !t.together && t.panes.count == 1, "one left: typing in all is off")
    t.take(s[2]); check(t.current == nil && t.typists.isEmpty, "none left")
    let many = TermSpace(.screens)
    check(many.add(some(16)) && many.room == 0 && !many.add(some(1)) && many.panes.count == 16, "sixteen and no more")
    check(!TermSpace(.screens).add(some(17)) && !TermSpace(.files).add(some(1)), "nor all at once, nor among files")
}

// MARK: Groups and the latest places
do {
    let home = fm.temporaryDirectory.appendingPathComponent("term-groups-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: home) }
    let st = TermStore(folder: home)
    var g = TermGroup(name: "Shop", places: ["local", "config:web", "saved:1"])
    try? st.put(g); g.name = "Shop 2"; try? st.put(g)
    for p in ["config:a", "config:b", "config:a"] { st.visited(p) }
    for i in 0..<20 { st.visited("config:n\(i)") }
    st.visited("config:a")
    var c = TermCommand(text: "df -h"); c.group = "  Disk "; try? st.put(c.tidied)
    let again = TermStore(folder: home)
    check(again.groups == [g] && again.recent.count == 8 && again.recent.first == "config:a" && Set(again.recent).count == 8, "kept: \(again.groups) \(again.recent)")
    check(again.commands.first?.group == "Disk", "a command's group")
    let mixed = [("b", "x", "G2"), ("", "y", "G10"), ("a", "z", ""), ("", "w", "G2")].map { TermCommand(name: $0.0, text: $0.1, group: $0.2) }
    check(TermCommand.inOrder(mixed).map(\.text) == ["z", "w", "x", "y"], "commands in the order they are listed")
    c.group = String(repeating: "x", count: 41); check(c.problem == .group, "a long group name"); c.group = "a\nb"; check(c.problem == .group, "one line")
    try? again.remove(group: g.id); check(TermStore(folder: home).groups.isEmpty, "a group removed")
    check(!TermGroup(name: "", places: ["local"]).isFine && !TermGroup(name: "x").isFine && !TermGroup(name: "x", places: Array(repeating: "local", count: 17)).isFine, "a group that will not do")
}

// MARK: Groups of servers: what a form lets through, and servers that are gone
do {
    let home = fm.temporaryDirectory.appendingPathComponent("term-teams-\(UUID().uuidString)")
    defer { try? fm.removeItem(at: home) }
    try fm.createDirectory(at: home, withIntermediateDirectories: true)
    let file = home.appendingPathComponent("terminal.json")
    // Written by 1.36: one screen, a server twice, two groups of one name.
    try Data(#"{"version":1,"servers":[{"id":"1","name":"Shop","address":"a.example","user":"","port":"","key":"","note":""}],"commands":[],"recent":[],"groups":[{"id":"x","name":"One","places":["local"]},{"id":"y","name":"Two","places":["config:web","config:web","saved:1"]},{"id":"z","name":"Two","places":["config:web","config:db"]}]}"#.utf8).write(to: file)
    let st = TermStore(folder: home)
    let old = [TermGroup(id: "x", name: "One", places: ["local"]), TermGroup(id: "y", name: "Two", places: ["config:web", "config:web", "saved:1"]), TermGroup(id: "z", name: "Two", places: ["config:web", "config:db"])]
    check(!st.isLocked && st.groups == old, "groups of an earlier version load unchanged: \(st.groups)")
    st.visited("local")
    check(TermStore(folder: home).groups == old, "and stay so when something else is saved")

    // What an earlier version reads: the same names of fields, and nothing it would refuse.
    struct Was: Decodable { struct Group: Decodable, Equatable { var id, name: String; var places: [String] }; var version: Int; var groups: [Group] }
    func was() throws -> [Was.Group] { try JSONDecoder().decode(Was.self, from: Data(contentsOf: file)).groups }

    // A server removed here: the group keeps its place and says its name.
    var all: [TermSession.Kind] { [.local] + st.servers.map { .saved($0) } + ["web", "new"].map { .server($0) } }
    check(st.groups[1].found(in: all).map(\.id) == ["config:web", "config:web", "saved:1"] && st.groups[1].missing(from: all).isEmpty, "opens all, a server twice too")
    try st.remove(server: "1")
    let again = TermStore(folder: home), g = again.groups[1]
    check(!again.isLocked && g.places == old[1].places && g.found(in: all).map(\.id) == ["config:web", "config:web"], "a removed server: the group is whole, the others open")
    check(g.missing(from: all) == ["saved:1"] && g.name(ofMissing: "saved:1") == "Shop" && again.groups[2].names == nil, "and it is told by its name")
    check(again.groups[2].missing(from: all) == ["config:db"] && again.groups[2].name(ofMissing: "config:db") == "db", "one that is gone from ~/.ssh/config")
    check(!TermGroup(name: "x", places: ["saved:9"]).name(ofMissing: "saved:9").isEmpty, "gone before its name was kept")
    let read = try was()
    check(read == old.map { .init(id: $0.id, name: $0.name, places: $0.places) }, "an earlier version put back reads them all")

    // Changed: name and servers; what is no longer in it is forgotten.
    var e = g; e.name = "  Three "; e.turn("saved:1"); e.turn("config:new"); try again.put(e)
    let done = TermStore(folder: home)
    check(done.groups.map(\.id) == ["x", "y", "z"] && done.groups[1] == TermGroup(id: "y", name: "Three", places: ["config:web", "config:web", "config:new"]), "edited in its place: \(done.groups[1])")
    e.turn("config:web"); check(e.places == ["config:new"], "a server that is in it twice goes whole")
    try done.remove(group: "y")
    check(TermStore(folder: home).groups.map(\.id) == ["x", "z"], "removed alone")

    // The form.
    let some = done.groups
    func wrong(_ n: String, _ p: [String], id: String = "new") -> TermGroup.Problem? { TermGroup(id: id, name: n, places: p).problem(among: some) }
    check(wrong("A", ["local", "config:a"]) == nil && wrong("A", ["config:a", "config:a"]) == nil, "two screens are enough")
    check(wrong("A", ["local"]) == .few && wrong("A", []) == .few && wrong("A", (0..<17).map { "config:\($0)" }) == .many, "fewer than two, more than sixteen")
    check(wrong(" ", ["a", "b"]) == .noName && wrong(String(repeating: "x", count: 61), ["a", "b"]) == .name && wrong("a\nb", ["a", "b"]) == .name, "names")
    check(wrong("two ", ["a", "b"]) == .taken && wrong("Two", ["a", "b"], id: "z") == nil && wrong("One", ["a", "b"], id: "z") == .taken, "one name each, but its own")
    var full = TermGroup(name: "F", places: (0..<16).map { "config:\($0)" })
    check(!full.turn("local") && full.places.count == 16 && full.turn("config:3") && full.turn("local") && full.places.last == "local", "sixteen and no more")
} catch { check(false, "groups of servers: \(error)") }
do {
    let was = Lang.override; defer { Lang.override = was }; Lang.override = .en
    check([["config:a", "config:b"], ["local", "config:a"], ["config:a", "config:a"], ["config:a"]].map { TermGroup(places: $0).count } == ["2 servers", "2 screens", "2 screens", "1 server"], "counted as what they are")
}

check([nil, "Maximize", "Fill"].allSatisfy { TermTopClick(action: $0, old: false) == .zoom } && TermTopClick(action: "None", old: true) == .nothing && TermTopClick(action: "Minimize", old: false) == .minimize && TermTopClick(action: nil, old: true) == .minimize, "two clicks on the top do what the person has set")

// MARK: The list on the left, and the library
do {
    func one() -> TermSession { TermSession(.local, TermLaunch(path: "/bin/cat", arguments: [], environment: [:], folder: "/"), cols: 20, rows: 5, keep: TermKeep()) }
    let t = TermSpace(.start), a = one(), b = one()
    check(t.showsSide, "the Station has its pages")
    t.add([a]); check(!t.showsSide, "one terminal: no list")
    t.side = true; check(!t.showsSide, "nothing to list, even when asked")
    t.add([b]); check(t.showsSide && t.side == nil, "two seen together")
    t.side = false; check(!t.showsSide, "put away")
    t.take(b); check(!t.showsSide && t.side == nil, "one again")
    check(!TermSpace(.files).showsSide, "files have the width")

    for lang in [Lang.en, .vi] {
        Lang.override = lang
        let all = TermRecipe.all
        check(all.count > 50 && Set(all.map(\.text)).count == all.count && Set(all.map { $0.group + $0.name }).count == all.count, "each once")
        for r in all {
            let c = r.command
            check(c.problem == nil && c.tidied == c && c.typed == r.text, "can be saved as it is: \(r.text)")
            check(r.text.hasSuffix(" ") == !r.asks.isEmpty && !(r.text + r.asks).contains { "{}".contains($0) }, "what is asked for: \(r.text)")
            check(!r.text.hasSuffix("  ") && r.name.count <= 34, "short: \(r.name)")
        }
        let groups = TermRecipe.groups()
        check(Set(groups.map(\.name)).count == groups.count && groups.reduce(0) { $0 + $1.list.count } == all.count, "groups are whole")
    }
    // A command that only looks holds no word that changes something, and the other way round.
    let acts = ["restart", " up ", "pull", "reload", "-xzf", "keygen", "copy-id", " rm", "prune", "kill", " stop", "delete", "reboot"]
    for r in TermRecipe.all { check(acts.contains { r.text.contains($0) } == r.changes, "marked: \(r.text)") }
    Lang.override = .vi
    check(TermRecipe.groups("DOCKER").first?.name == "Docker" && !TermRecipe.groups("o dia").isEmpty && TermRecipe.groups("zzz").isEmpty, "found by name, letters without marks too")
    Lang.override = nil
    check(TermCommand(text: " docker logs -f  ").tidied.text == "docker logs -f " && TermCommand(text: "   ").tidied.text.isEmpty, "one space at the end stays")
}

// The keys: one list for the window, the page, the menu and the tips.
do {
    let shown = TermKeys.all.flatMap(\.lines), listed = shown.flatMap { $0.acts + $0.more }
    check(listed.count == TermAct.allCases.count && Set(listed) == Set(TermAct.allCases), "each once in the list: \(Set(TermAct.allCases).subtracting(listed))")
    for a in TermAct.allCases {
        let k = TermKeys.key(a)
        check(TermKeys.stroke(k.mods, k.char, k.code ?? 200) == .act(a), "\(a): what is shown does it")
        check(k.mods.contains(.command) || (k.mods.contains(.control) && k.char == "\t"), "\(a): the shell keeps its keys")
        for l in [Lang.en, .vi] { Lang.override = l; check(!TermKeys.name(a).isEmpty && TermKeys.name(a).count <= 28, "\(a): a short name") }
    }
    Lang.override = nil
    check(Set(TermAct.allCases.map(TermKeys.label)).count == TermAct.allCases.count, "no key twice")
    check(TermKeys.label(.big) == "⇧⌘↩" && TermKeys.label(.moveLeft) == "⌥⇧⌘←" && TermKeys.label(.full) == "⌃⌘F" && TermKeys.label(.nextTab) == "⌃⇥", "signs in the usual order")
    check(shown.contains { $0.keys == ["⌥⌘←→↑↓"] } && shown.contains { $0.keys == ["⌘G", "⇧⌘G"] } && shown.contains { $0.keys == ["⌘1–9"] }, "arrows on one sign, others apart")
    check(TermKeys.stroke([.command, .shift], "T", 17) == .act(.reopen) && TermKeys.stroke([.command, .shift], "|", 42) == .act(.commands) && TermKeys.stroke([.command, .shift], "+", 24) == .act(.larger) && TermKeys.stroke(.command, "=", 24) == .act(.larger) && TermKeys.stroke([.command, .shift], "}", 30) == .act(.nextTab), "letters as Shift gives them, and the second ways")
    check(TermKeys.label(.together) == "⌘B" && TermKeys.stroke(.command, "b", 11) == .act(.together) && TermKeys.stroke([.command, .shift], "I", 34) == .act(.together) && TermKeys.stroke(.control, "b", 11) == nil, "typing in all: two ways, and Ctrl-B is the shell's")
    check(TermKeys.stroke([.command, .option, .numericPad, .function], "\u{F702}", 123) == .act(.left), "arrows as macOS sends them")
    check(TermKeys.stroke(.command, "3", 20) == .tab(3) && TermKeys.stroke([.command, .option], "9", 25) == nil && TermKeys.stroke(.command, "0", 29) == .act(.usual), "numbers")
    for (m, c, k) in [(NSEvent.ModifierFlags.control, "c", UInt16(8)), (.control, "d", 2), (.control, "r", 15), ([], "\t", 48), (.option, "f", 3), (.command, "c", 8), (.command, "v", 9), (.command, "a", 0), ([], "\u{F700}", 126)] { check(TermKeys.stroke(m, c, k) == nil, "left alone: \(c)") }
}

// The panel at the right: which page, and when it is open.
do {
    let name = "term-aside-\(UUID().uuidString)", d = UserDefaults(suiteName: name)!
    defer { d.removePersistentDomain(forName: name) }
    check(TermAside.allCases == [.commands, .history, .library, .settings], "four pages, in this order")
    check(TermAside.home(d) == .commands, "at first the commands")
    TermAside.keep(home: .history, d); check(TermAside.home(d) == .history, "the history is remembered")
    for p in [TermAside.library, .settings] {
        TermAside.keep(home: p, d); check(TermAside.home(d) == .history, "\(p) is not what it opens on")
        d.set(p.rawValue, forKey: "terminalPanelPage"); check(TermAside.home(d) == .commands, "\(p) in the file: the commands")
        check(TermAsideWay(home: p).page == .commands, "\(p) is no home")
        TermAside.keep(home: .history, d)
    }
    var w = TermAsideWay(home: .history)
    w.turn(to: .library); check(w.page == .library && w.home == .history, "to the library")
    w.start(); check(w.page == .history, "opened again it is not at the library")
    check(w.settings(open: false) && w.page == .settings, "the settings' key opens it there")
    check(!w.settings(open: true), "and shuts it, for it was shut")
    w.start(); check(w.page == .history, "and it does not come back at the settings")
    for p in [TermAside.commands, .history, .library] {
        w.turn(to: p); check(w.settings(open: true) && w.page == .settings && w.settings(open: true) && w.page == p, "from \(p) to the settings and back")
    }
    w.turn(to: .commands); w.turn(to: .settings); check(w.settings(open: true) && w.page == .commands, "the same after its tab was pressed")
    w.start(); _ = w.settings(open: false); w.turn(to: .settings); check(!w.settings(open: true), "its own tab again changes nothing")
    _ = w.settings(open: false); w.turn(to: .history); check(w.settings(open: true) && w.settings(open: true) && w.page == .history, "from the settings to a page, there again, and back to that page")

    var s = TermAsideStand()
    check(!s.open, "at the Station: shut"); s.onServer = true; check(!s.open, "there still")
    s.screens = true; check(s.open, "on a server: open by itself"); s.onServer = false; check(!s.open, "on this Mac: shut")
    check(s.flip() && s.open && s.chosen == true, "the button opens it, remembered"); s.screens = false; check(!s.open, "and at the Station it is shut all the same")
    check(!s.flip() && s.open && s.chosen == true, "opened there: for now only"); check(!s.flip() && !s.open && s.chosen == true, "and shut there, nothing changes beside a terminal")
    _ = s.flip(); s.screens = true; s.screens = false; check(!s.open, "gone with the page it was opened at")
    s = TermAsideStand(chosen: nil, screens: true)
    check(!s.flip(visit: true) && s.open && s.chosen == nil, "for the settings: not remembered"); s.visit = false; s.onServer = true; check(s.open && s.chosen == nil, "a server still opens it by itself")
    check(s.flip() && !s.open && s.chosen == false, "shut on a server: it stays shut"); s.onServer = false; s.onServer = true; check(!s.open, "on the next one too")

    let k = TermKeep(lines: 50_000, megabytes: 64)
    check(!k.cuts(lines: 50_000, bytes: 64 << 20) && k.cuts(lines: 50_001, bytes: 0) && k.cuts(lines: 0, bytes: (64 << 20) + 1), "asked only when lines would go")
}

// Groups fold, stay so, and what is searched for is never hidden in one.
do {
    let d = UserDefaults(suiteName: "term-tests-\(getpid())")!
    defer { d.removePersistentDomain(forName: "term-tests-\(getpid())") }
    var f = TermFolds.saved(d)
    check(f.isOpen("commands/Docker") && f.isOpen("station/recent"), "open at first")
    f.turn("commands/Docker"); f.save(d)
    let again = TermFolds.saved(d)
    check(again == f && !again.isOpen("commands/Docker") && again.isOpen("commands/docker") && again.isOpen("station/Docker"), "folded after a relaunch, that one only")
    check(again.isOpen("commands/Docker", searching: true), "open while searching")
    f.turn("commands/Docker"); f.save(d)
    check(TermFolds.saved(d).isOpen("commands/Docker") && f.shut.isEmpty, "and open again")
    for i in 0..<(TermFolds.most + 20) { f.turn("commands/\(i)") }
    f.save(d)
    check(TermFolds.saved(d).shut.count == TermFolds.most && !f.isOpen("commands/\(TermFolds.most + 19)") && f.isOpen("commands/0"), "no more than so many are remembered")
    d.set(7, forKey: "terminalFolded")
    check(TermFolds.saved(d).shut.isEmpty, "something else in its place")
}

// The history: what is a prompt, and what is not.
for p in ["$ ", "root@host:/path# ", "me@web-1:~/a b$ ", "[me@web-1 ~]$ ", "[root@db etc]# ", "host% ", "me@mac ~ % ", "~/code ❯ ", "❯ ", "➜  app git:(main) ✗ ", "/ # ", "bash-3.2$ ", "(venv) me@web-1:~$ ", "fish /tmp> ", "\u{E0B0} "] {
    check(TermPrompt.isPrompt(p), "a shell asks: \(p)")
}
for p in ["", "Password:", "Password: ", "[sudo] password for me: ", "me@web-1's password: ", "Enter passphrase for key '/a/b': ", "mysql> ", "app=# ", "app=> ", "app-# ", ">>> ", "Continue? [y/N] ", "Are you sure (yes/no)? ", "50% ", "Progress: 12.5%", "quote> ", "Token: ", "PIN ", "Total price $ "] {
    check(!TermPrompt.isPrompt(p), "a program, or nothing: \(p)")
}
check(TermPrompt.command("ls -la ") == "ls -la" && TermPrompt.command(" ls") == nil && TermPrompt.command("  ") == nil && TermPrompt.command("") == nil, "a space before it: not to be kept")
check(TermPrompt.command("cat <<EOF") == nil && TermPrompt.command("echo 'a") == nil && TermPrompt.command("ls \\") == nil && TermPrompt.command("ls |") == nil && TermPrompt.command("echo \"it's\"") == "echo \"it's\"", "the first of several lines")
check(TermPrompt.command("(reverse-i-search)`do': docker ps") == "docker ps" && TermPrompt.command("!!") == nil && TermPrompt.command("********") == nil, "searched, repeated, starred")

// Secrets are never kept. Every kind here, and commands that only look like it.
for s in ["mysql -u root -phunter2 shop", "mysqldump --password=hunter2 shop", "curl -H 'Authorization: Bearer abcdef' https://api.example", "curl -H 'X-Api-Key: abc' https://api.example",
          "curl -u me:hunter2 https://x.example", "curl -ume:hunter2 https://x.example", "curl --user me:hunter2 x.example", "git clone https://me:hunter2@git.example/a.git", "psql postgres://app:hunter2@db.example/shop",
          "export API_KEY=abc", "API_TOKEN=abc ./run", "export DB_PASSWORD='a b'", "PGPASSWORD=x psql", "SECRET=x", "AWS_SECRET_ACCESS_KEY=x aws s3 ls", "PRIVATE_KEY=0xabc node a.js", "MNEMONIC='a b c' node a.js",
          "docker login -u me -p hunter2", "docker run -e POSTGRES_PASSWORD=x postgres", "redis-cli -a hunter2 ping", "redis-cli CONFIG SET requirepass hunter2", "sshpass -p hunter2 ssh a", "echo hunter2 | sudo -S ls",
          "echo x | docker login --password-stdin", "openssl enc -aes256 -pass pass:hunter2 -in a", "tool --token abc", "tool --api-key=abc", "tool --secret abc", "tool -password abc", "zip -P hunter2 a.zip a", "7z a -phunter2 a.7z a",
          "gh secret set A --body x", "vault kv put a b=c", "echo ghp_abcdef123456", "echo AKIAABCDEFGHIJKLMNOP", "npm config set //r.example/:_authToken abc", "kubectl create secret generic a --from-literal=b=c",
          "echo 'me:hunter2' | chpasswd", "htpasswd -b f me hunter2", "mysql -e \"ALTER USER a IDENTIFIED BY 'x'\"", "http x.example 'Cookie: a=b'", "curl 'https://x.example/?access_token=abc'", "cast send --private-key 0xabc",
          "echo eyJhbGciOiJI.eyJzdWIi.abc", "Hunter2!x", "echo 0x" + String(repeating: "ab", count: 32), "scp me:hunter2@web-1:/a .", "curl -d '{\"password\": \"x\"}' x.example"] {
    check(TermSecret.isIn(s) && TermPrompt.command(s) == nil, "has a secret: \(s)")
}
for s in ["ls -la", "docker compose logs -f --tail 200 api", "ssh -p 2222 me@web-1", "ssh -i ~/.ssh/id_ed25519 web-1", "mysql -u root -p shop", "mysqldump -u root -p shop", "git checkout 0123456789abcdef0123456789abcdef01234567", "tail -n 200 -F /var/log/app.log",
          "docker run -p 8080:80 nginx", "scp a.txt web-1:/tmp", "scp me@web-1:/tmp/a .", "journalctl -u ssh -n 50", "ssh-keygen -t ed25519", "cat /etc/passwd", "passwd", "sudo -s", "sudo systemctl restart nginx", "git push origin main", "make test",
          "kubectl get secrets", "docker pull x@sha256:" + String(repeating: "a1", count: 32), "chmod 600 ~/.ssh/authorized_keys", "grep -r 'monkey=' src", "echo $PATH", "curl https://x.example:8080/a", "sort -k 2 a", "rsync -av a/ me@web-1:/srv/a/", "git log --author=me"] {
    check(TermPrompt.command(s) == s, "may be kept: \(s)")
}

// The history taken off a screen: what the server shows is fed, what is pressed is told.
do {
    final class Desk {
        let c: TermCore; var ran: [String] = []
        init(_ cols: Int = 60) { c = TermCore(cols: cols, rows: 10); c.watch.on = true; c.watch.onRan = { [unowned self] in self.ran.append($0) } }
        func press(_ s: String) { c.watch.pressed(Array(s.utf8), c) }
        /// Each key and its echo, then Return.
        func type(_ s: String, echo: Bool = true, enter: Bool = true) { for k in s { press(String(k)); if echo { c.feed(String(k)) } }; if enter { press("\r"); c.feed("\r\n") } }
    }
    var d = Desk()
    d.c.feed("root@host:/path# "); d.type("ls -la"); check(d.ran == ["ls -la"] && !d.c.watch.waits, "a plain one: \(d.ran)")
    d.c.feed("[sudo] password for me: "); d.type("hunter2", echo: false); check(d.ran.count == 1, "a password that is not shown: \(d.ran)")
    d.c.feed("Token: "); d.type("hunter2"); check(d.ran.count == 1, "nor one that is")
    d.c.feed("mysql> "); d.type("select 1;"); check(d.ran.count == 1, "nor what is said to a program")
    d.c.feed("root@host:/path# "); d.type(" ls"); d.c.feed("root@host:/path# "); d.type(""); check(d.ran.count == 1, "a space first, or nothing")
    d.c.feed("root@host:/path# "); d.type("sleep 9", enter: false); d.press("\u{3}"); d.c.feed("^C\r\nroot@host:/path# "); check(d.ran.count == 1, "Ctrl-C")
    d.type("uptime"); check(d.ran.last == "uptime" && d.ran.count == 2, "and after it: \(d.ran)")
    d.c.feed("root@host:/path# "); d.press("\u{1b}[A"); d.c.feed("uptime"); d.press("\r"); d.c.feed("\r\n"); check(d.ran.count == 3 && d.ran.last == "uptime", "up-arrow: \(d.ran)")
    d.c.feed("root@host:/path# "); d.type("cat /etc/ho", enter: false); d.press("\t"); d.c.feed("sts "); d.press("\r"); d.c.feed("\r\n"); check(d.ran.last == "cat /etc/hosts", "tab: \(d.ran)")
    d.c.feed("root@host:/path# "); d.press("\u{12}"); d.c.feed("\r\u{1b}[K(reverse-i-search)`': "); d.press("u"); d.c.feed("\r\u{1b}[K(reverse-i-search)`u': uptime"); d.press("\r")
    d.c.feed("\r\u{1b}[Kroot@host:/path# uptime\r\n"); check(d.ran.last == "uptime" && d.ran.count == 5, "Ctrl-R: \(d.ran)")
    // The answer comes late, as over a slow line.
    d.c.feed("root@host:/path# "); for k in "df -h" { d.press(String(k)) }; d.press("\r"); d.c.feed("df -h\r\nroot@host:/path# "); check(d.ran.last == "df -h", "echo after Return: \(d.ran)")
    // Typed ahead, while something runs.
    for k in "id\r" { d.press(String(k)) }; d.c.feed("id\r\n"); check(d.ran.last == "id", "typed ahead: \(d.ran)")
    // Several lines pasted into a shell that takes them one by one.
    d.c.feed("root@host:/path# "); d.press("one 1\rtwo 2\r"); d.c.feed("one 1\r\nout\r\nroot@host:/path# two 2\r\n"); check(d.ran.suffix(2) == ["one 1", "two 2"], "pasted lines: \(d.ran)")
    d.c.feed("\u{1b}[?1049h\u{1b}[Hroot@host:/path# "); d.type("edited"); d.c.feed("\u{1b}[?1049l"); check(d.ran.last == "two 2", "a full-screen program: \(d.ran)")
    let n = d.ran.count; d.c.feed("\r\nroot@host:/path# "); d.type("export DB_PASSWORD=hunter2"); check(d.ran.count == n, "a secret in it")
    d.c.feed("root@host:/path# "); d.type("echo \u{1b}[8m", enter: false); d.c.feed("\u{1b}[8mhunter2\u{1b}[0m"); d.press("\r"); d.c.feed("\r\n"); check(d.ran.count == n, "drawn so that it is not seen")
    d.c.feed("root@host:/path# "); d.c.watch.on = false; d.type("uptime"); check(d.ran.count == n, "switched off")

    d = Desk(24)
    let long = "docker compose logs -f --tail 200 api worker web"
    d.c.feed("me@web-1:~$ "); d.type(long); check(d.ran == [long], "over several rows: \(d.ran)")
    d.c.feed("me@web-1:~$ "); d.type("echo 1234567"); check(d.ran.last == "echo 1234567", "exactly to the edge: \(d.ran)")
    d = Desk(40)
    d.c.feed("~ % " + "\u{1b}[31C09:12\u{1b}[36D"); d.type("ls -la"); check(d.ran == ["ls -la"], "a prompt on the right: \(d.ran)")
    d.c.feed("~ % " + "\u{1b}[31C09:12\u{1b}[36D"); d.type("ls", enter: false); d.press("\r"); d.c.feed("\u{1b}[29C09:13\r\n"); check(d.ran.count == 2 && d.ran.last == "ls", "that has changed: \(d.ran)")
    d.c.feed("~ % " + "\u{1b}[31C09:12\u{1b}[36D"); d.type(""); check(d.ran.count == 2, "and nothing typed: \(d.ran)")
    // Noise with Return in between: nothing breaks, and no line of a flood is taken for long.
    var seed: UInt64 = 7; func next() -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) }
    for _ in 0..<300 { d.press(["\r", "a", "\u{1b}[A", "\u{3}"][next() % 4]); d.c.feed((0..<40).map { _ in UInt8(next() % 256) }) }
    for _ in 0..<1000 { d.c.feed("line\r\n") }
    check(!d.c.watch.waits, "it stops waiting")
}

// The file of the history.
do {
    let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("term-recall-\(getpid())")
    defer { try? FileManager.default.removeItem(at: folder) }
    let now = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
    var h = TermRecall(folder: folder, now: now)
    h.add("ls", place: "a", name: "web-1", at: now.addingTimeInterval(-2 * day)); h.add("uptime", place: "a", name: "web-1", at: now.addingTimeInterval(-day)); h.add("ls", place: "b", name: "web-2", at: now); h.add("ls", place: "a", name: "web-1", at: now)
    check(h.all.map(\.text) == ["ls", "ls", "uptime"] && h.all[0].times == 2 && h.all[0].place == "a" && h.all[1].times == 1, "once for each place, with a count, newest first")
    h.saveNow()
    let mode = (try? FileManager.default.attributesOfItem(atPath: h.url.path))?[.posixPermissions] as? Int
    check(mode == 0o600, "for the person alone: \(String(describing: mode))")
    check(TermRecall(folder: folder, now: now).all == h.all, "the same after a relaunch")
    check(TermRecall(folder: folder, now: now.addingTimeInterval(TermRecall.days * day - 100)).all.count == 2, "old ones go")
    h = TermRecall(folder: folder, now: now)
    check(TermRecall.days(h.all, place: "b", words: "").flatMap(\.ran).count == 1 && TermRecall.days(h.all, place: nil, words: "LS").flatMap(\.ran).count == 2 && TermRecall.days(h.all, place: nil, words: "web-2").flatMap(\.ran).count == 1, "found by place, words and name")
    h.remove(h.all[0]); check(!h.all.contains { $0.place == "a" && $0.text == "ls" }, "one removed")
    for i in 0..<(TermRecall.most + 50) { h.add("echo \(i)", place: "a", name: "web-1", at: now) }
    h.saveNow(); check(h.all.count == TermRecall.most && h.all[0].text == "echo \(TermRecall.most + 49)", "no more than so many")
    h.clear(); check(h.all.isEmpty && !FileManager.default.fileExists(atPath: h.url.path), "cleared: no file is left")
    try! Data(#"{"version":1,"ran":[{"text":"export A_TOKEN=x","place":"a","name":"n","at":1800000000,"times":1},{"text":"ls","place":"a","name":"n","at":1800000000,"times":1}]}"#.utf8).write(to: h.url)
    check(TermRecall(folder: folder, now: now).all.map(\.text) == ["ls"] && !(try! String(contentsOf: h.url, encoding: .utf8)).contains("TOKEN"), "a secret from before the rule goes, from the file too")
    try! Data(#"{"version":2,"ran":[]}"#.utf8).write(to: h.url)
    h = TermRecall(folder: folder, now: now); h.add("ls", place: "a", name: "n"); h.saveNow()
    check(h.isLocked && (try! String(contentsOf: h.url, encoding: .utf8)) == #"{"version":2,"ran":[]}"#, "a newer version is left alone")
    try! Data("{{{".utf8).write(to: h.url)
    h = TermRecall(folder: folder, now: now); check(!h.isLocked && h.all.isEmpty, "a damaged one: starts again")
}

// Suggested names: the rules, what a model may be told, and what is taken from its answer.
do {
    let was = Lang.override; defer { Lang.override = was }; Lang.override = .vi
    func cmd(_ text: String, _ name: String, _ group: String = "Docker") -> TermCommand { TermCommand(name: name, text: text, group: group) }
    func names(_ t: String, _ all: [TermCommand] = [], _ g: String = "Docker") -> TermNames { TermNaming.command(t, group: g, among: all) }
    let docker = [cmd("docker logs -f api", "Log api"), cmd("docker logs -f worker", "Log worker"), cmd("docker restart api", "Khởi động lại api")]

    // As the group names them.
    check(names("docker logs -f web", docker).list.first == "Log web" && names("docker logs -f web", docker).sure, "what differs in the command differs in the name")
    check(names("docker logs --tail 50 -f web", docker).list.first == "Log web", "other options, the same kind of name")
    check(names("tail -f /var/log/web.log", [cmd("tail -f /var/log/api.log", "Xem api")]).list.first == "Xem web", "the part of a path that differs")
    check(names("pg_dump blog", [cmd("pg_dump shop", "Backup Shop")]).list.first == "Backup Blog", "its capital")
    check(names("docker stop web", [cmd("docker restart api", "restart api"), cmd("docker logs api", "log api")]).list.first == "stop web", "English and small letters, as there")
    check(names("docker logs -f web", [cmd("docker logs -f api", "Cái hay xem")]).list.first == "Log web", "a name that says nothing of the command is no pattern")
    check(names("docker logs -f web", [cmd("docker logs -f api", "Theo dõi")]).list.allSatisfy { $0.contains("web") }, "nor is it said again")
    // Taken, nearly the same, none.
    let taken = names("docker logs -f web", docker + [cmd("docker logs web", "log WEB")]).list
    check(!taken.isEmpty && !taken.contains { TermFolder.same($0, "Log web") }, "never a name the group has: \(taken)")
    check(names("foo --bar baz") == TermNames(list: ["foo baz"]) && names("") == TermNames(), "no rule knows it: a plain name, not sure, so the model is still asked")
    check(names("ffmpeg -i a.mov a.mp4") == TermNames(list: ["ffmpeg a.mov"]) && names("openssl x509 -in cert.pem -noout") == TermNames(list: ["openssl x509"]), "the program and what it is about")
    for t in ["foo", "x", String(repeating: "x", count: 600), "ping 203.0.113.7", "nmap -p 22 203.0.113.7", "foo root@203.0.113.7", "foo -i ~/.ssh/id_shop", "foo ~/.ssh/config", "gpg --import shop.key", "foo --token=abcd1234abcd1234",
              "export API_TOKEN=abcd1234abcd1234", "API_TOKEN=abcd1234abcd1234 foo", "foo https://user:hunter22@shop.example/x", "foo 2001:db8::7", "$(cat x)", "{ foo; }", "for i in 1 2; do foo $i; done", "| foo", "'", "…", "--", "a=b"] {
        let n = TermNaming.command(t, group: "", among: [], closed: ["shop"], language: .vi)
        check(n.list.count >= 1 && !n.sure && n.list.allSatisfy { x in !x.isEmpty && x.count <= 60 && x != t && !["203.0", "2001:", "shop", "hunter", "abcd", ".ssh", "id_", "root", ".key"].contains(where: x.contains) }, "always a name, and nothing private in it: \(t.prefix(40)) → \(n.list)")
    }
    do {
        var all: [TermCommand] = []
        for i in 0..<6 { let n = TermNaming.command("foo \(i)x", group: "g", among: all, language: .vi).list.first ?? ""; check(!n.isEmpty && !all.contains { TermFolder.same($0.name, n) }, "never a name the group has: \(n)"); all.append(TermCommand(name: n, text: "foo \(i)x", group: "g")) }
        all = [TermCommand(name: "foo a", text: "foo a.b", group: "g"), TermCommand(name: "foo a 2", text: "foo b.a", group: "g")]
        check(TermNaming.command("foo a", group: "g", among: all, language: .vi).list == ["Chạy foo a"], "nor the command itself")
    }
    for r in TermRecipe.all { for l in [Lang.vi, .en] {
        let t = r.text + (r.asks.isEmpty ? "" : "api"), p = TermParts(t)
        check(TermNaming.rule(p, l)?.names.isEmpty == false, "the rules name every command of the library: \(t)")
    } }
    check(TermNaming.near("Log web", "xem log web") && !TermNaming.near("Log web", "Log api"), "nearly the same is no choice")
    // The library's own, in both languages; and by the rules alone, as for a command that is not quite in it.
    for (l, least) in [(Lang.vi, 0.7), (.en, 0.7)] {
        Lang.override = l
        let all = TermRecipe.all, plain = all.filter(\.asks.isEmpty)
        check(plain.allSatisfy { r in names(r.text).list.first == r.name && names(r.text).sure }, "\(l): the library's name")
        for r in all { let n = names(r.text + (r.asks.isEmpty ? "" : "api")); check(!n.list.isEmpty && n.list.count <= 3 && n.list.allSatisfy { $0.count <= 60 }, "\(l): \(r.text) has a name") }
        let ruled = all.count { !(TermNaming.rule(TermParts($0.text + ($0.asks.isEmpty ? "" : "api")), l)?.names ?? []).isEmpty }
        check(Double(ruled) >= Double(all.count) * least, "\(l): the rules alone name \(ruled) of \(all.count)")
        if ProcessInfo.processInfo.environment["NAMING"] != nil { print("\(l): the rules alone name \(ruled) of \(all.count)") }
    }
    Lang.override = .vi
    for (t, n) in [("docker compose -f prod.yml up -d web", "Chạy web"), ("cd /srv/shop && git pull && docker compose up -d", "Cập nhật shop"), ("tail -100f /srv/shop/logs/error.log", "Log shop error"), ("lsof -i :3000", "Ai đang dùng cổng 3000"),
                   ("ssh web-1 'docker ps'", "Container đang chạy trên web-1"), ("pg_dump -U shop shopdb > out.sql", "Sao lưu database shopdb"), ("service nginx restart", "Khởi động lại nginx")] { check(names(t).list.first == n, "\(t): \(names(t).list)") }
    check(!names("docker rm $(docker ps -aq)").list.contains { $0.contains("$") || $0.contains("ps") }, "not what another command is to say")

    // Servers and groups of them.
    let web = [TermServer(name: "web-1", address: "203.0.113.10"), TermServer(name: "web-2", address: "203.0.113.11"), TermServer(name: "db", address: "203.0.113.12")]
    check(TermNaming.server("203.0.113.40", user: "root", among: web).first == "web-3", "the next of a row")
    check(TermNaming.server("198.51.100.7", user: "root", among: []) == ["Server 7"] && TermNaming.server("", user: "", among: web).isEmpty && TermNaming.server("a b", user: "", among: []).isEmpty, "a number alone, and none")
    check(TermNaming.server("api.shop.com.vn", user: "", among: []).first == "API shop", "a name from a name")
    check(!TermNaming.server("db.example", user: "", among: web).contains("db"), "not one that is there")
    check(TermNaming.group(["Web bán hàng", "API bán hàng"], taken: []).first == "Bán hàng" && TermNaming.group(["web-1", "web-2"], taken: ["web"]) == ["web-1 + web-2"], "what they share")
    check(TermNaming.group(["web-1"], taken: []).isEmpty && TermNaming.group(["a", "b", "c"], taken: []).count == 1 && TermNaming.group(["a", "b", "c"], taken: ["Group 1", "Nhóm 1"]).allSatisfy { !["Group 1", "Nhóm 1"].contains($0) }, "nothing shared: a number, and a free one")

    // The question: the approved words, the nearest last, inside its limit.
    check(TermNaming.system == "Suggest 3 different names for the last shell command, best first, one per line, nothing else. At most 5 words each, in the language and style of the names above." && TermNaming.longest == 1000, "as approved")
    check(TermNaming.tokens(String(decoding: try! JSONSerialization.data(withJSONObject: TermNaming.shape), as: UTF8.self)) <= TermNaming.shapeCost, "the shape is counted at no less than it is")
    let q = TermNaming.question("docker logs -f web", group: "Docker", among: docker)!
    check(q.hasSuffix("docker restart api => Khởi động lại api\ndocker logs -f worker => Log worker\ndocker logs -f api => Log api\ndocker logs -f web =>") && q.contains("Group: Docker\n"), "the nearest stand last: \(q)")
    let long = (0..<400).map { cmd("docker run --name việc-\($0) " + String(repeating: "đường/dẫn ", count: 30), "Chạy việc số \($0) đặc biệt") }
    let big = TermNaming.question("docker run --name web " + String(repeating: "x", count: 400), group: "Docker", among: long)!
    check(TermNaming.tokens(TermNaming.system) + TermNaming.shapeCost + TermNaming.tokens(big) <= 1000 && big.split(separator: "\n").allSatisfy { $0.count <= 160 + 4 + 60 }, "never over the limit, each command cut")
    check(TermNaming.question("docker run x", group: "Docker", among: (0..<60).map { cmd("docker run a\($0)", "Chạy a\($0)") })!.components(separatedBy: "\n").count <= 1 + 20 + 3 + 1, "twenty examples at most")
    // What never leaves.
    let secret = "export API_TOKEN=abcd1234abcd1234abcd"
    check(TermNaming.question(secret, group: "Docker", among: docker) == nil && !names(secret).list.contains { $0.contains("abcd") }, "a command with a secret")
    check(!names("mysql -u root -pHunter2 shop").list.contains { $0.contains("Hunter2") || $0.contains("shop") }, "its name says nothing of it")
    let mixed = docker + [cmd("docker run -e DB_PASSWORD=hunter2hunter2 db", "Chạy db"), cmd("docker login -p hunter2hunter2", "Đăng nhập", "Khác"), cmd("ssh root@203.0.113.9 docker ps", "Xem docker"), cmd("docker -H 203.0.113.10 ps", "Docker xa"), cmd("docker pull registry.shop.example/web", "Tải web")]
    for g in ["Docker", "Khác", ""] {
        let q = TermNaming.question("docker logs -f web", group: g, among: mixed, closed: ["203.0.113.10", "registry.shop.example"])!
        check(!q.contains("hunter2") && !q.contains("203.0.113") && !q.contains("shop.example"), "no secret and no server among the examples of “\(g)”")
    }
    for t in ["ssh web-1", "scp a.sql db:/tmp", "ping 198.51.100.7", "rsync -a x deploy@web:/srv", "sudo ssh -p 22 x", "curl http://203.0.113.4/health"] { check(TermNaming.question(t, group: "", among: []) == nil, "\(t): says where a server is") }
    check(TermNaming.question("curl http://127.0.0.1:3000/health", group: "", among: []) != nil && TermNaming.question("npm i @types/node", group: "", among: []) != nil, "this Mac's own number, and a package")

    // An answer, however it comes.
    func read(_ a: String) -> [String] { TermNaming.read(a, command: "docker logs -f web", taken: ["Log api"]) }
    check(read("Log web\nXem nhật ký web\nWeb: dòng mới") == ["Log web", "Xem nhật ký web", "Web: dòng mới"], "as asked: \(read("Log web\nXem nhật ký web\nWeb: dòng mới"))")
    check(read("Here are 3 names:\n1. **Log web**\n2) \"Nhật ký web\"\n- docker logs -f web => `Web log mới`.") == ["Log web", "Nhật ký web", "Web log mới"], "numbers, quotes and a sentence go: \(read("Here are 3 names:\n1. **Log web**\n2) \"Nhật ký web\"\n- docker logs -f web => `Web log mới`."))")
    check(read("<think>hmm\nLog x</think>\nLog web") == ["Log web"] && read("<think>still at it") == [], "its thinking is not a name")
    check(read("Log api\nLog web\nlog WEB\n" + String(repeating: "rất dài ", count: 20)) == ["Log web"], "taken, twice, too long")
    // In the shape that was asked for: whole, cut off, with words round it, empty.
    let three = ["Log web", "Nhật ký web", "Web log mới"], shaped = #"{"best":"Log web","second":"Nhật ký web","third":"Web log mới"}"#
    check(read(shaped) == three && read("Here you go:\n```json\n" + shaped + "\n```\nHope it helps!") == three && read("<think>{\"best\":\"no\"}</think>" + shaped) == three, "whole, or with words round it")
    check(read(#"{ "best" : "Log web",\n "second" : "Nhật k"#) == ["Log web"] && read(#"{"best":"Log w"#) == [], "cut off: only what is whole")
    check(read(#"{"best":"","second":"","third":""}"#) == [] && read("{}") == [] && read(#"{"best":"Log \"web\" a","second":"Log api","third":"Log api"}"#) == [#"Log "web" a"#], "empty, quoted, taken")
    check(read(#"["Log web", "Nhật ký web"]"#) == ["Log web", "Nhật ký web"] && read(#"{"best":"Log web\nNhật ký web","second":"","third":""}"#) == ["Log web", "Nhật ký web"], "a list, and all in one")
    check(read(#"{"error":"no"}"#) == [] && read("{\"error\":") == [], "another shape is no name")
    check(read("Log\u{1b}[31m web\u{7}\u{202e}").allSatisfy { TermCommand.isLine($0) && !$0.unicodeScalars.contains("\u{202e}") }, "no key is in it")
    check(read("") == [] && read("```\n```") == [] && read("I'm sorry, I can not help with naming that shell command for you today.") == [], "nothing usable")

    // Fast enough to be worked out at every key, with the store full.
    let many = (0..<500).map { cmd("docker logs -f svc-\($0) --since 1h", "Log svc-\($0)", $0 % 2 == 0 ? "Docker" : "Khác") }, t0 = Date()
    for _ in 0..<5 { _ = names("docker logs -f web --since 1h", many) }
    let each = Date().timeIntervalSince(t0) / 5
    check(each < 0.3, "at every key: \(each) s")
    if ProcessInfo.processInfo.environment["NAMING"] != nil { let t1 = Date(); _ = TermNaming.question("docker logs -f web --since 1h", group: "Docker", among: many); print("names in \(Int(each * 1000)) ms, the question in \(Int(Date().timeIntervalSince(t1) * 1000)) ms, unoptimised, 500 commands") }
}

// How far a connection has come, from ssh's own words (Term/TermTrace.swift). The lines are those of OpenSSH 10.6 on macOS, with made-up names.
do {
    func d(_ f: String, _ s: String, _ n: Int = 1) -> String { "debug\(n): \(f):12 (bin=/usr/bin/ssh, pid=7): \(s)\r\n" }
    let way: [(String, TermStep, Bool)] = [
        (d("ssh.c:load_public_identity_files()", "identity file /Users/x/.ssh/id type 2"), .unknown, false),
        (d("sshconnect.c:ssh_connect_direct()", "Connecting to web.example port 22."), .address, false),
        (d("sshconnect.c:ssh_connect_direct()", "Connecting to web.example [203.0.113.7] port 22."), .reach, false),
        (d("sshconnect.c:ssh_connect_direct()", "Connection established."), .answer, false),
        (d("kex.c:kex_exchange_identification()", "Local version string SSH-2.0-OpenSSH_10.6"), .answer, false),
        (d("kex.c:kex_exchange_identification()", "Remote protocol version 2.0, remote software version OpenSSH_9.6"), .key, false),
        (d("sshconnect2.c:order_hostkeyalgs()", "no algorithms matched; accept original", 3), .key, false),
        (d("kex.c:kex_input_kexinit()", "SSH2_MSG_KEXINIT received"), .key, false),
        ("sshconnect.c:check_host_key():1469 (bin=/usr/bin/ssh, pid=7): Warning: Permanently added 'web.example' (ED25519) to the list of known hosts.\r\n", .key, true),
        (d("kex.c:kex_input_newkeys()", "SSH2_MSG_NEWKEYS received"), .sign, false),
        (d("kex.c:kex_input_ext_info()", "SSH2_MSG_EXT_INFO received"), .sign, false),
        (d("sshconnect2.c:userauth_pubkey()", "Offering public key: /Users/x/.ssh/id"), .sign, false),
        ("sshconnect2.c:ssh_userauth2():489 (bin=/usr/bin/ssh, pid=7): Authenticated to web.example ([203.0.113.7]:22) using \"publickey\".\r\n", .shell, false),
        (d("ssh.c:ssh_session2()", "Requesting no-more-sessions@openssh.com"), .shell, false)]
    var r = TermTraceReader()
    for (l, step, shown) in way { let out = r.read(Array(l.utf8)); check(r.step == step && out.isEmpty != shown, "\(l) → \(r.step), \(out)") }
    check(r.log.count == way.count - 1 && !r.log.contains { $0.contains("bin=") }, "the details, tidy: \(r.log)")
    // Cut anywhere, it comes to the same.
    let whole = Array(way.map(\.0).joined().utf8)
    for n in [1, 2, 3, 7, 64, 1000] {
        var c = TermTraceReader(), out: [String] = []
        for i in stride(from: 0, to: whole.count, by: n) { out += c.read(whole[i..<min(i + n, whole.count)]) }
        check(c.step == r.step && c.log == r.log && out == ["Warning: Permanently added 'web.example' (ED25519) to the list of known hosts."], "in pieces of \(n)")
    }
    for n in 0..<whole.count where n % 5 == 0 { var c = TermTraceReader(); let a = c.read(whole[..<n]), b = c.read(whole[n...]); check(c.log == r.log && a.count + b.count == 1, "cut at \(n)") }

    // Words that are not known, or that say another part of ssh is at work, never leave a wrong step standing.
    func at(_ l: [String]) -> TermStep { var r = TermTraceReader(); _ = r.read(Array(l.joined().utf8)); return r.step }
    let reach = d("sshconnect.c:ssh_connect_direct()", "Connecting to web.example [203.0.113.7] port 22.")
    check(at([d("new.c:thing()", "Something new")]) == .unknown && at(["Something new\n"]) == .unknown && at([]) == .unknown, "nothing known")
    check(at([reach, d("sshconnect2.c:userauth_pubkey()", "Something new")]) == .unknown, "signing in, not reaching")
    check(at([reach, d("kex.c:kex_send_kexinit()", "Something new")]) == .unknown && at([reach, d("ssh.c:ssh_session2_open()", "x")]) == .unknown, "nor here")
    check(at([d("sshconnect.c:ssh_proxy_connect()", "Executing proxy command: exec nc x 22")]) == .reach, "by way of another")
    check(at([d("mux.c:mux_client_request_session()", "master session id: 2")]) == .shell, "over a connection that is there")
    check(at(["debug1: Connecting to web.example [203.0.113.7] port 22.\n"]) == .unknown, "only what was asked for is read")

    // The person's own LogLevel: what it lets through is on the screen as ever.
    r = TermTraceReader()
    check(r.read(Array("debug1: Reading configuration data\r\n".utf8)) == ["debug1: Reading configuration data"], "their own details")
    check(r.read(Array(reach.utf8)) == ["debug1: Connecting to web.example [203.0.113.7] port 22."] && r.read(Array(d("kex.c:x()", "deep", 2).utf8)).isEmpty, "as deep as they asked")
    r = TermTraceReader(); let long = r.read([UInt8](repeating: 65, count: 100_000)); check(long.count == 12 && r.rest().count == 1, "a line without an end is not kept: \(long.count)")
    r = TermTraceReader(); for i in 0..<2000 { _ = r.read(Array(d("ssh.c:x()", "\(i)").utf8)) }; check(r.log.count == TermTraceReader.mostLog && r.log.last == "1999", "the details have an end")
    r.forget(); check(r.log.isEmpty && r.said.isEmpty, "and go")
    _ = r.read([0xFF, 0xFE, 0x0A, 0x64, 0x65, 0x62, 0x75, 0x67, 0x31, 0x3A, 0x20, 0x0A]); check(true, "odd bytes")

    // Why not, in plain words.
    func why(_ s: String..., through: Bool = false, changed: Bool = false) -> TermFault { TermFault(s, through: through, changed: changed) }
    let host = "ssh: connect to host web.example port 22: "
    check(why("ssh: Could not resolve hostname web.example: nodename nor servname provided, or not known") == .address, "address")
    check(why(host + "Operation timed out") == .silent && why(host + "Connection refused") == .refused && why(host + "No route to host") == .noRoute && why(host + "Network is unreachable") == .noRoute, "reaching")
    check(why("Host key verification failed.") == .keyRefused && why("@@@", "Host key verification failed.", changed: true) == .keyChanged, "keys")
    check(why("x@web.example: Permission denied (publickey).") == .denied && why("Received disconnect from 203.0.113.7 port 22:2: Too many authentication failures", "Disconnected from 203.0.113.7 port 22") == .tooMany, "signing in")
    check(why("kex_exchange_identification: read: Connection reset by peer", "Connection reset by 203.0.113.7 port 22") == .closed && why("Connection closed by UNKNOWN port 65535", through: true) == .between, "closed")
    check(why("/Users/x/.ssh/config: line 3: Bad configuration option: foo", "/Users/x/.ssh/config: terminating, 1 bad configuration options") == .config && why("Something new") == .other && why() == .other, "others")

    // Only letters count as speaking, and not the ones just typed.
    var e = TermEars(); check(!e.hears(Array("\u{1b}]0;title\u{7}\u{1b}[?2004h\r\n  \u{1b}(B\u{1b}[1;31m".utf8)), "nothing to read yet"); check(e.hears([65]), "a letter")
    let all = Array("\u{1b}]0;tit\u{1b}\\\u{1b}[31m".utf8); for n in 0...all.count { e = TermEars(); check(!e.hears(all[..<n]) && !e.hears(all[n...]), "cut at \(n)") }
    var t = TermEcho(); t.typed(Array("ls\r\u{3}".utf8)); check(t.strip(Array("ls".utf8)).isEmpty && Array(t.strip(Array("\r\n^Cok".utf8))) == Array("ok".utf8), "the echo of what was typed")
    t = TermEcho(); t.typed(Array("ab".utf8)); check(Array(t.strip(Array("password: ".utf8))) == Array("password: ".utf8), "a question is not an echo")
}

print(failures == 0 ? "OK — \(checks) terminal checks passed" : "\(failures)/\(checks) terminal checks FAILED")
exit(failures == 0 ? 0 : 1)
