import Foundation

// Tests for Tools/PermissionRules.swift: which feature needs which permission, the count on the gear, what a click does.

var failures = 0, checks = 0
Lang.override = .en
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

let none = PermFeatures()
var all = PermFeatures(); all.autoPaste = true; all.autoDecode = true; all.buddy = true; all.buddyAgent = true
all.notifyWaiting = true; all.notifyHealth = true

// Accessibility is always needed: the translate shortcut reads the selection.
check(PermRules.usedBy(.accessibility, none) == ["translate the selection"], "accessibility always")
check(PermRules.usedBy(.accessibility, all).count == 4, "accessibility lists every feature")
// Others only when their feature is on.
check(PermRules.usedBy(.notifications, none).isEmpty && PermRules.usedBy(.screen, none).isEmpty, "nothing on, nothing needed")
check(PermRules.usedBy(.notifications, all) == ["Claude waiting", "Mac Health"], "notifications by switch")
var agentOff = all; agentOff.buddyAgent = false
check(PermRules.usedBy(.screen, agentOff).isEmpty, "screen only for buddy tasks")
var agentNoBuddy = all; agentNoBuddy.buddy = false
check(PermRules.usedBy(.screen, agentNoBuddy).isEmpty, "tasks switch without the buddy needs nothing")
check(PermRules.usedBy(.microphone, all).isEmpty && PermRules.usedBy(.speech, all).isEmpty, "voice never required")

// the count
let ask: [PermKind: PermState] = [:]
check(PermRules.missing(ask, none) == 1, "fresh install: accessibility only")
check(PermRules.missing(ask, all) == 3, "all on, none granted: accessibility, notifications, screen")
let granted = Dictionary(uniqueKeysWithValues: PermKind.allCases.map { ($0, PermState.on) })
check(PermRules.missing(granted, all) == 0, "all granted")
var refused = granted; refused[.notifications] = .off
check(PermRules.missing(refused, all) == 1 && PermRules.missing(refused, none) == 0, "refused counts only when needed")
var noMic = granted; noMic[.microphone] = .off; noMic[.speech] = .ask
check(PermRules.missing(noMic, all) == 0, "microphone never counted")

// listed rows
check(PermRules.listed(.accessibility, .ask, none), "accessibility always listed")
check(!PermRules.listed(.screen, .ask, none) && PermRules.listed(.screen, .on, none), "screen: when needed or granted")
check(!PermRules.listed(.microphone, .ask, none) && PermRules.listed(.microphone, .ask, agentOff), "mic: while the buddy is on")

// a click
check(PermRules.step(.ask) == .ask && PermRules.step(.off) == .settings && PermRules.step(.on) == .none, "steps")

// names in both languages
Lang.override = .vi
check(PermKind.screen.name == "Ghi màn hình" && PermRules.usedBy(.screen, all) == ["giao việc cho nhân vật"], "Vietnamese")

print(failures == 0 ? "Permission tests: \(checks) passed" : "Permission tests: \(failures) of \(checks) FAILED")
exit(failures == 0 ? 0 : 1)
