import Foundation

AxPane.current = .accessibility   // the same on every Mac

// Tests for Tools/PermissionRules.swift: which feature needs which permission, the count on the gear, what a click does.

var failures = 0, checks = 0
Lang.override = .en
func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    checks += 1
    if !c() { failures += 1; print("FAIL (line \(line)): \(m)") }
}

let none = PermFeatures()
var all = PermFeatures(); all.translateKey = true; all.speakKey = true; all.sendKey = true; all.autoPaste = true; all.autoDecode = true; all.buddy = true; all.buddyAgent = true
all.notifyWaiting = true; all.notifyHealth = true

// Accessibility is always needed: the translate shortcut reads the selection.
check(PermRules.usedBy(.accessibility, none).isEmpty, "no shortcut that reads the selection: accessibility is not needed")
var byKey = PermFeatures(); byKey.translateKey = true
check(PermRules.usedBy(.accessibility, byKey) == ["translate the selection"], "with its shortcut on it is")
byKey.translateKey = false; byKey.speakKey = true
check(PermRules.usedBy(.accessibility, byKey) == ["read the selection aloud"], "the other one too")
var noSend = all; noSend.sendKey = false
check(PermRules.onFirstUse(.automation, noSend).isEmpty && !PermRules.onFirstUse(.automation, all).isEmpty, "Finder is asked only with the send-file shortcut")
check(!PermUse.translate.ready("").contains("press") && !PermUse.speak.ready("").contains("press"), "a shortcut that is off is not named")
check(PermRules.usedBy(.accessibility, all).count == 5, "accessibility lists every feature")
// Others only when their feature is on.
check(PermRules.usedBy(.notifications, none).isEmpty && PermRules.usedBy(.screen, none).isEmpty, "nothing on, nothing needed")
check(PermRules.usedBy(.notifications, all) == ["Claude waiting", "Mac Health"], "notifications by switch")
var agentOff = all; agentOff.buddyAgent = false
check(PermRules.usedBy(.screen, agentOff).isEmpty, "screen only for buddy tasks")
var agentNoBuddy = all; agentNoBuddy.buddy = false
check(PermRules.usedBy(.screen, agentNoBuddy).isEmpty, "tasks switch without the buddy needs nothing")
check(PermRules.usedBy(.microphone, all).isEmpty && PermRules.usedBy(.speech, all).isEmpty, "voice never required")

// asked for on first use: never needed, never counted
check(PermRules.onFirstUse(.microphone, all) == ["typing by voice", "talking with the buddy", "voice calls"], "the microphone serves typing, talking and calls")
check(PermRules.onFirstUse(.speech, all) == ["typing by voice", "talking with the buddy"], "speech recognition only for typing and talking")
check(PermRules.onFirstUse(.automation, all) == ["the send-file shortcut"], "Finder for the send shortcut")
check(PermKind.allCases.allSatisfy { PermRules.onFirstUse($0, agentNoBuddy).isEmpty }, "without the buddy nothing asks later")
check(PermKind.allCases.allSatisfy { PermRules.usedBy($0, all).isEmpty != PermRules.onFirstUse($0, all).isEmpty }, "every permission has a feature, needed or on first use")

// each switch alone names its feature under the right permission
func only(_ set: (inout PermFeatures) -> Void) -> [PermKind: [String]] {
    var f = PermFeatures(); set(&f)
    return Dictionary(uniqueKeysWithValues: PermKind.allCases.map { ($0, PermRules.usedBy($0, f).filter { $0 != "translate the selection" }) }).filter { !$0.value.isEmpty }
}
check(only { $0.autoPaste = true } == [.accessibility: ["auto-paste"]], "auto-paste")
check(only { $0.autoDecode = true } == [.accessibility: ["decode badge"]], "decode badge")
check(only { $0.buddy = true; $0.buddyAgent = true } == [.accessibility: ["buddy tasks"], .screen: ["buddy tasks"]], "buddy tasks need two")
check(only { $0.notifyWaiting = true } == [.notifications: ["Claude waiting"]], "Claude waiting")
check(only { $0.notifyHealth = true } == [.notifications: ["Mac Health"]], "Mac Health")

// what the page names: what is broken without it, all it serves with it
check(PermRules.uses(.notifications, .off, all) == ["Claude waiting", "Mac Health"], "refused: only what stops")
check(PermRules.uses(.notifications, .on, all) == ["Claude waiting", "Mac Health", "new versions", "shared port links"], "granted: also what shows up by itself")
check(PermRules.uses(.screen, .on, none).isEmpty, "granted and unused: no feature is named")

// the count
var fresh = PermFeatures(); fresh.autoPaste = true   // the four shortcuts start switched off
check(PermRules.missing(fresh) { _ in .ask } == 1, "fresh install: accessibility only")
check(PermRules.missing(none) { _ in .ask } == 0, "nothing that needs one: none is missing")
check(PermRules.missing(all) { _ in .ask } == 3, "all on, none granted: accessibility, notifications, screen")
check(PermRules.missing(all) { _ in .on } == 0, "all granted")
let refused: (PermKind) -> PermState = { $0 == .notifications ? .off : .on }
check(PermRules.missing(all, refused) == 1 && PermRules.missing(none, refused) == 0, "refused counts only when needed")
check(PermRules.missing(all) { [.microphone, .automation].contains($0) ? .off : $0 == .speech ? .ask : .on } == 0, "first-use permissions never counted")

// listed rows
check(PermRules.listed(.accessibility, .ask, fresh) && !PermRules.listed(.accessibility, .ask, none) && PermRules.listed(.accessibility, .on, none), "accessibility: when needed or granted")
check(!PermRules.listed(.screen, .ask, none) && PermRules.listed(.screen, .on, none), "screen: when needed or granted")
for k in [PermKind.microphone, .speech, .automation] {
    check(!PermRules.listed(k, .ask, none) && PermRules.listed(k, .ask, agentOff) && PermRules.listed(k, .off, agentOff), "\(k): while the buddy is on")
}

// groups: every permission in exactly one, no empty group, the count equals the marked rows
check(PermGroup.allCases.flatMap(\.kinds).map(\.rawValue).sorted() == PermKind.allCases.map(\.rawValue).sorted(), "each permission once")
check(PermGroup.allCases.allSatisfy { !$0.kinds.isEmpty }, "no group without a permission")
check(PermGroup.ears.kinds == [.microphone, .speech] && PermGroup.hands.kinds == [.accessibility], "hearing is two permissions")
let full = PermRules.page(all) { _ in .ask }
check(full.map(\.group) == PermGroup.allCases && full.allSatisfy { !$0.rows.isEmpty }, "all on: every group has rows, in order")
check(full.flatMap(\.rows).filter { !PermRules.usedBy($0.kind, all).isEmpty && $0.state != .on }.count == PermRules.missing(all) { _ in .ask }, "as many marked rows as the gear counts")
let idle = PermRules.page(fresh) { _ in .ask }
check(idle.map(\.group) == PermGroup.allCases && idle.filter { !$0.rows.isEmpty }.map(\.group) == [.hands], "a fresh install: only typing and clicking, the others nothing needs yet")
check(PermRules.page(none) { $0 == .screen ? .on : .ask }[1].rows.map(\.kind) == [.screen], "a granted one stays listed when nothing uses it")

// a click
check(PermRules.step(.ask) == .ask && PermRules.step(.off) == .settings && PermRules.step(.on) == .none, "steps")

// names in both languages
Lang.override = .vi
check(PermKind.screen.name == "Ghi màn hình" && PermRules.usedBy(.screen, all) == ["giao việc cho nhân vật"], "Vietnamese")
let vi = PermGroup.allCases.map { [$0.name, $0.about] } + PermKind.allCases.map { [$0.name] }
Lang.override = .en
let en = PermGroup.allCases.map { [$0.name, $0.about] } + PermKind.allCases.map { [$0.name] }
check(zip(vi, en).allSatisfy { zip($0, $1).allSatisfy { $0 != $1 && !$0.isEmpty && !$1.isEmpty } }, "every group and permission is named in both languages")

// MARK: The card (Tools/PermissionAsk.swift)

for u in PermUse.allCases {
    let words = { [u.title, u.why, u.still, u.ready("⌘⇧V"), u.instead ?? "-"] }
    let e = words(); Lang.override = .vi; let v = words(); Lang.override = .en
    check(zip(e, v).allSatisfy { ($0 != $1 || $0 == "-") && !$0.isEmpty && !$1.isEmpty }, "\(u): the card is written in both languages")
    check(!u.kinds.isEmpty && !u.icon.isEmpty, "\(u) needs something")
}
check(Set(PermUse.allCases.flatMap(\.kinds)) == Set(PermKind.allCases), "every permission has a feature whose card asks for it")

let nothing: (PermKind) -> PermState = { _ in .ask }, everything: (PermKind) -> PermState = { _ in .on }
check(PermUse.allCases.allSatisfy { PermAsk.answer($0, everything, later: Set(PermUse.allCases)) == .go }, "allowed: no card, whatever was said before")
check(PermUse.allCases.allSatisfy { PermAsk.answer($0, nothing, later: []) == .card }, "first press without it: the card")
check(PermUse.allCases.filter { PermAsk.answer($0, nothing, later: Set(PermUse.allCases)) == .quiet } == [.paste, .vaultPaste, .sendFile, .notices], "after not now: what works without it goes on quietly")
check(PermAsk.answer(.vaultPaste, nothing, later: [.paste]) == .card, "not now is for one feature")
check(PermAsk.answer(.voice, { $0 == .microphone ? .on : .off }, later: []) == .card, "one of two is not enough")

check(PermAsk.stale(madeFor: "a", now: "b", on: false), "granted to another signature")
check(!PermAsk.stale(madeFor: "a", now: "a", on: false) && !PermAsk.stale(madeFor: nil, now: "b", on: false) && !PermAsk.stale(madeFor: "a", now: "b", on: true) && !PermAsk.stale(madeFor: "a", now: nil, on: false), "switched off by hand, never known, working, unsigned: not that")
check(PermAsk.how(.accessibility, .off, stale: true) == .stale && PermAsk.how(.screen, .off, stale: true) == .settings && PermAsk.how(.microphone, .ask, stale: false) == .ask && PermAsk.how(.accessibility, .on, stale: true) == .on, "what one press does")

var has: [PermKind: PermHow] = [:]
let how: (PermKind) -> PermHow = { has[$0] ?? .ask }
// Two of macOS's questions, one press.
var f = PermFlow(.voice, how)
check(f.press()?.kind == .microphone && f.stage == .waiting(.microphone), "the microphone first")
check(f.read(how) == nil && f.stage == .waiting(.microphone), "nothing new: goes on waiting")
has[.microphone] = .on
check(f.answered(.microphone, how)?.kind == .speech && f.stage == .waiting(.speech), "allowed: the next one, without another press")
has[.speech] = .settings
check(f.read(how) == nil && f.answered(.speech, how) == nil && f.stage == .ask && f.next?.how == .settings, "refused: back to the card, which now leads to System Settings")
check(f.press()?.how == .settings && f.answered(.speech, how) == nil && f.stage == .waiting(.speech), "System Settings open: waits for the switch")
has[.speech] = .on
check(f.read(how) == nil && f.stage == .ready, "the switch: ready")
// Accessibility has no yes or no of its own: the answer to macOS's box is the switch.
has = [:]; f = PermFlow(.paste, how); _ = f.press(); has[.accessibility] = .settings
check(f.answered(.accessibility, how) == nil && f.stage == .waiting(.accessibility), "Accessibility: asked is not refused")
has = [.screen: .on]; f = PermFlow(.tasks, how)
check(f.press()?.kind == .accessibility, "what is allowed already is not asked again")
has = [.screen: .on, .accessibility: .on]
check(PermFlow(.tasks, how).stage == .ready, "nothing missing: ready at once")

// MARK: Where macOS keeps it, by version

func mac(_ a: Int, _ b: Int, _ c: Int = 0) -> AxPane { .of(OperatingSystemVersion(majorVersion: a, minorVersion: b, patchVersion: c)) }
check(mac(15, 7) == .accessibility && mac(26, 0) == .accessibility && mac(26, 9) == .accessibility, "26 and earlier")
check(mac(27, 0) == .device && mac(27, 2, 9) == .device, "27.0 to 27.2")
check(mac(27, 3) == .override && mac(27, 3, 1) == .override && mac(27, 10) == .override && mac(28, 0) == .override, "27.3 and later")

check(AxGrant.of(trusted: false, everywhere: nil, post: false) == .none && AxGrant.of(trusted: true, everywhere: nil, post: false) == .all, "before 27.3: yes or no")
check(AxGrant.of(trusted: true, everywhere: true, post: false) == .all, "27.3: every app, also before the app is reopened")
check(AxGrant.of(trusted: true, everywhere: false, post: false) == .few, "27.3: Choose Apps is not enough")
check(AxGrant.of(trusted: true, everywhere: false, post: true) == .all, "may press keys: nothing is taken away")

check(PermAsk.how(.accessibility, .off, stale: true, few: true) == .few && PermAsk.how(.accessibility, .on, stale: false, few: true) == .on, "a few apps")
for pane in [AxPane.accessibility, .device] {
    check(PermHow.allHows.allSatisfy { PermStep.list(pane, $0).isEmpty }, "\(pane): a switch, no steps")
}
check(PermStep.list(.override, .ask) == [.add, .whole, .warning, .allow] && PermStep.list(.override, .settings) == PermStep.list(.override, .ask), "27.3: four steps")
check(PermStep.list(.override, .few) == [.remove, .add, .whole, .warning, .allow] && PermStep.list(.override, .stale).first == .remove, "27.3: off the list first")
check(PermStep.list(.override, .on).isEmpty, "allowed: none")

for pane in [AxPane.accessibility, .device, .override] {
    AxPane.current = pane
    Lang.override = .en; let e = PermKind.accessibility.name; Lang.override = .vi
    check(e != PermKind.accessibility.name, "\(pane): named in both languages")
    check(PermRules.step(.off, .accessibility) == (pane == .override ? .ask : .settings) && PermRules.step(.off, .microphone) == .settings && PermRules.step(.on, .accessibility) == .none, "\(pane): the button in the settings")
}
AxPane.current = .override
Lang.override = .en
check(PermKind.accessibility.name == "System & App Protection Override", "27.3's name")
let steps: [PermStep] = [.remove, .add, .whole, .warning, .allow]
let inEn = steps.map { [$0.title(.en), $0.text(.en)] }
Lang.override = .vi
check(zip(inEn, steps).allSatisfy { $0[0] != $1.title(.en) && $0[1] != $1.text(.en) }, "every step in both languages")
check(PermStep.whole.title(.en).contains("Override System Protections"), "Dev Buddy in Vietnamese on an English Mac: the button as it is there")
check(PermStep.warning.text(.vi).contains("Hủy"), "the warning step says how to refuse")

// System Settings' own words.
let keys = ["ACCESSIBILITY", "ACCESSIBILITY_ADD_BYPASS", "ACCESSIBILITY_BYPASS_ALLOW", "ACCESSIBILITY_ADD_CHOOSE_APPS", "ACCESSIBILITY_ADD_MENU_RECENTLY_REQUESTED"]
let fr = Dictionary(uniqueKeysWithValues: keys.map { ($0, "fr " + $0) })
check(PaneWords.of(["fr": fr, "en": fr], languages: ["fr-CA"]).pane == "fr ACCESSIBILITY", "the Mac's language, whichever it is")
check(PaneWords.of(nil, languages: ["vi-VN"]) == .vi && PaneWords.of(nil, languages: ["en-VN", "vi-VN"]) == .en && PaneWords.of(["fr": [:]], languages: ["fr"]) == .en, "not found: the words we know")
if AxPane.of(ProcessInfo.processInfo.operatingSystemVersion) == .override, let t = NSDictionary(contentsOfFile: PaneWords.file) as? [String: Any] {
    check(PaneWords.of(t, languages: ["en"]) == .en && PaneWords.of(t, languages: ["vi"]) == .vi, "the words we know are the ones on this Mac")
}
AxPane.current = .accessibility; Lang.override = .en

print(failures == 0 ? "Permission tests: \(checks) passed" : "Permission tests: \(failures) of \(checks) FAILED")
exit(failures == 0 ? 0 : 1)

extension PermHow { static var allHows: [PermHow] { [.on, .ask, .settings, .stale, .few] } }
