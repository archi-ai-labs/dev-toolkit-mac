import AppKit

// Tests for ⌘Q and the log of endings (Tools/Quit.swift). Nothing is shown; the log goes to a temp folder.
var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

check(QuitKey.act(front: false, panel: false, closable: false) == .nothing, "nothing in front: nothing happens")
check(QuitKey.act(front: true, panel: true, closable: true) == .panel, "the panel shuts its own way")
check(QuitKey.act(front: true, panel: false, closable: true) == .close, "a window closes")
check(QuitKey.act(front: true, panel: false, closable: false) == .escape, "a card or a form shuts as with Esc")

let day = Date(timeIntervalSince1970: 0)
check(QuitLog.adding(.asked("Dock"), version: "1.2.3", at: day, to: "") == "1970-01-01T00:00:00Z 1.2.3 quit event from Dock\n", "one line")
check(QuitLog.adding(.asked("a\nb"), version: "1", at: day, to: "").filter(\.isNewline).count == 1, "a name cannot break the line")
var log = ""
for i in 0..<70 { log = QuitLog.adding(.menu, version: "\(i)", at: day, to: log) }
check(log.split(separator: "\n").count == QuitLog.most && log.contains(" 69 menu") && !log.contains(" 19 menu"), "only the newest stay")

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("quit-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: folder) }
QuitLog.write(.signal, version: "1", in: folder); QuitLog.write(.off, version: "2", in: folder)
let kept = (try? String(contentsOf: folder.appendingPathComponent("quit.log"), encoding: .utf8)) ?? ""
check(kept.contains("1 SIGTERM") && kept.contains("2 turned off"), "written, one after the other")

print(failures == 0 ? "quit: \(checks) checks passed" : "quit: \(failures) of \(checks) FAILED")
exit(failures == 0 ? 0 : 1)
