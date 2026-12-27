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

// The file: kept private, put back whole, never overwritten when it cannot be read.
let fm = FileManager.default, folder = fm.temporaryDirectory.appendingPathComponent("term-store-\(UUID().uuidString)")
defer { try? fm.removeItem(at: folder) }
let store = TermStore(folder: folder)
check(store.servers.isEmpty && !store.isLocked && !fm.fileExists(atPath: folder.path), "nothing is written by looking")
var cmd = TermCommand(name: "Log", text: "tail -f 'a b'", runs: true)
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
    check(!t.together, "nothing to type along with")
    check(t.add([s[1], s[2]], at: 0) && t.panes.map { p in s.firstIndex { $0 === p } } == [1, 2, 0] && t.current === s[1], "put in before it")
    t.together = true
    check(t.together && t.typists.count == 3 && t.typists[0] === s[1], "all of them get what is typed")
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
            check(c.problem == nil && c.tidied == c && !c.runs, "can be saved as it is: \(r.text)")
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
    check(TermKeys.stroke([.command, .option, .numericPad, .function], "\u{F702}", 123) == .act(.left), "arrows as macOS sends them")
    check(TermKeys.stroke(.command, "3", 20) == .tab(3) && TermKeys.stroke([.command, .option], "9", 25) == nil && TermKeys.stroke(.command, "0", 29) == .act(.usual), "numbers")
    for (m, c, k) in [(NSEvent.ModifierFlags.control, "c", UInt16(8)), (.control, "d", 2), (.control, "r", 15), ([], "\t", 48), (.option, "f", 3), (.command, "c", 8), (.command, "v", 9), (.command, "a", 0), ([], "\u{F700}", 126)] { check(TermKeys.stroke(m, c, k) == nil, "left alone: \(c)") }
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

// What a click on a notification opens.
do {
    func t(_ id: String, _ category: String = "", _ session: String? = nil, _ action: String? = nil) -> Notice.Target? { Notice.target(id: id, category: category, session: session, action: action) }
    check(t(Notice.health + "swap.used") == .health("swap.used") && t(Notice.health + "proc.ram:Some App") == .health("proc.ram:Some App"), "a health alert: the Health page at that alert")
    check(t(Notice.waiting + "1", "", "local_ab") == .session("local_ab") && t(Notice.waiting + "1", "", "host:app") == .session("host:app"), "a waiting session: that session")
    check(t(Notice.waiting + "1") == .sessions && t(Notice.waiting + "1", "", "https://x.example") == .sessions, "a session that cannot be opened: the list of them")
    check(t("tunnel-open", Notice.link) == .ports, "a shared link: Ports")
    check(t("update-9.9.9", Notice.update) == .about && t("update-9.9.9", Notice.update, nil, Notice.updateNow) == .update && t("update-9.9.9", Notice.update, nil, Notice.updateLater) == nil, "an update: About, its button installs, Later does nothing")
    check(t("something") == .home && t("something", "", nil, "close") == nil, "another kind: the panel; another button: nothing")
    check(Notice.link(session: "local_0a1b-2c")?.absoluteString == "claude://code/local_0a1b-2c", "the link goes straight to the session")
    check(["", "local_", "host:app", "local_a/../new?q=x", "local_a b", "local_é", "local_" + String(repeating: "a", count: 200)].allSatisfy { Notice.link(session: $0) == nil }, "no link for anything that is not a plain id")
    check(["update-9": Notice.update, "tunnel-open": Notice.link, Notice.health + "swap": "", Notice.waiting + "1": "", "x": ""].map { Notice.kind(id: $0.key, category: $0.value) }.sorted() == ["health", "link", "other", "update", "waiting"], "the kind that is logged")
    check(Notice.Target.session("local_ab").name == "session" && Notice.Target.session("host:cursor").name == "app" && Notice.Target.health("proc.ram:Some App").name == "health", "the log has no id and no app name")
    check(Notice.isDock(at: 100, heard: nil) && Notice.isDock(at: 100, heard: 60) && !Notice.isDock(at: 100, heard: 100.1) && !Notice.isDock(at: 100, heard: 99.9), "the Dock, or the notification just before or after")
}

print(failures == 0 ? "OK — \(checks) terminal checks passed" : "\(failures)/\(checks) terminal checks FAILED")
exit(failures == 0 ? 0 : 1)
