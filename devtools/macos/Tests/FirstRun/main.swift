import Foundation

// Tests for Tools/FirstRun.swift: who is new, and which language they start in. The rest of the app is not needed.
enum AppControl { static let isTestCopy = true }
enum AppSettings { static func load() -> (language: String?, theme: String?) { (nil, nil) } }

var failures = 0, checks = 0
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

check(FirstRun.isNew(kept: { _ in false }, data: false), "nothing on this Mac: new")
check(!FirstRun.isNew(kept: { _ in false }, data: true), "data of an earlier install: known")
for t in ["setupShown", "clip.translateEngines", "start.simple"] { check(!FirstRun.isNew(kept: { $0 == t }, data: false), "\(t): known") }
check(FirstRun.isNew(kept: { $0 == "NSWindow Frame" }, data: false), "what macOS writes says nothing")

check(FirstRun.language(["vi-VN", "en-US"]) == .vi && FirstRun.language(["en-VN", "vi-VN"]) == .en, "the first one it speaks")
check(FirstRun.language(["fr-FR", "vi-VN"]) == .vi && FirstRun.language(["fr-FR"]) == .en && FirstRun.language([]) == .en, "else the next, else English")

print(failures == 0 ? "First run tests: \(checks) passed" : "First run tests: \(failures) of \(checks) FAILED")
exit(failures == 0 ? 0 : 1)
