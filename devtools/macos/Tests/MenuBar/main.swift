import AppKit

// The item in the menu bar: what is kept, the move from the two old switches, and every look drawn off screen.
// `run-menubar-tests --shots DIR` writes the ready-made ones as pictures.

/// The app's own colours are made from NOW's stylesheet at build time.
enum Tones { static let crit = NSColor.systemRed, warn = NSColor.systemOrange }

var passed = 0, failed = 0
func check(_ ok: Bool, _ what: String, line: UInt = #line) {
    if ok { passed += 1 } else { failed += 1; print("  WRONG [line \(line)] \(what)") }
}
typealias Look = MenuBarLook

// MARK: Kept

let name = "devtools.menubar-test", d = UserDefaults(suiteName: name)!
check(Look.load(d) == Look([.mac, .claude]) && Look.load(d) == Look.sets[0].look, "nothing kept: as it always was")
for (stats, quota, want) in [(true, false, [Look.Part.mac]), (false, true, [.claude]), (false, false, [])] {
    d.set(stats, forKey: Look.oldStats); d.set(quota, forKey: Look.oldQuota)
    check(Look.load(d) == Look(want), "old switches \(stats) \(quota) are kept")
}
let mix = Look([.disk: .num, .mac: .bar, .wait: .short], .face)
mix.save(d)
check(Look.load(d) == mix, "a mix is saved and read back")
check(d.object(forKey: Look.oldStats) == nil && d.object(forKey: Look.oldQuota) == nil, "the old switches are gone after a save")
d.set(["parts": ["mac", "moon"], "icon": "x", "style": 3], forKey: Look.key)
check(Look.load(d) == Look([.mac]), "unknown values fall back")
check(Look([.disk, .claude, .mac]).parts == [.mac, .claude, .disk], "the order is fixed")
var one = Look([.mac, .claude])
one.set(.claude, nil); one.set(.claude, .num)
check(one == Look.sets[0].look, "off and on again is the same look")
one.set(.net, .bar)
check(one.styles[.net] == .num, "a style the part does not have becomes the plain one")
one.set(.mac, .bar); one.icon = .face
check(one.styles == [.mac: .bar, .claude: .num, .net: .num] && one.icon == .face, "one choice leaves the others alone")
check(Set(Look.sets.map(\.id)).count == 6 && Look.sets.allSatisfy { s in Look.sets.filter { $0.look == s.look }.count == 1 }, "the ready-made ones are all different")

// Kept by the version before, when one style was for every part: the same picture, whatever was chosen.
let before = ["num", "bar", "short"].flatMap { s in Look.Icon.allCases.map { (s, $0) } }
check(before.allSatisfy { s, icon in
    d.set(["parts": Look.Part.allCases.map(\.rawValue), "icon": icon.rawValue, "style": s], forKey: Look.key)
    let l = Look.load(d), style = Look.Style(rawValue: s)!
    return l.icon == icon && l.parts == Look.Part.allCases && l.parts.allSatisfy { l.styles[$0] == ($0 == .net && s == "bar" ? .num : style) }
}, "one style for all is carried to every part")
d.removePersistentDomain(forName: name)
d.synchronize()
try? FileManager.default.removeItem(at: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(name).plist"))

// MARK: Numbers

let point = Lang.current == .vi ? "," : "."
check(StatusImage.amount(nil) == "–" && StatusImage.amount(0) == "0 KB" && StatusImage.amount(12_300) == "12 KB", "small amounts")
check(StatusImage.amount(540_000) == "540 KB" && StatusImage.amount(999_700) == "1\(point)0 MB" && StatusImage.amount(99_970_000) == "100 MB", "rounding never makes a wider number")
check(StatusImage.amount(164e9) == "164 GB" && StatusImage.amount(1.5e12, short: true) == "1\(point)5T", "disk sizes")

// MARK: Drawn

var live = NowBadge(); live.live = true; live.quotaText = "11%·41%"; live.weekUsed = 41; live.waiting = 3
let full = StatusImage.Reading(cpu: 11, ram: 82, badge: live, down: 540_000, up: 1_200, free: 164e9, full: 65)
let face = NSImage(size: NSSize(width: 60, height: 70), flipped: false) { NSColor.systemGreen.setFill(); $0.fill(); return true }

/// Ink in a column range of the picture, to see that nothing touches or leaves the edges.
func ink(_ png: Data?, _ columns: (Int) -> Range<Int>) -> Int {
    guard let png, let r = NSBitmapImageRep(data: png) else { return -1 }
    return columns(r.pixelsWide).reduce(0) { n, x in n + (0..<r.pixelsHigh).filter { (r.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.05 }.count }
}
var drawn = 0
/// Every way to have the parts: each one hidden or in one of its styles.
let mixes = Look.Part.allCases.reduce([[:]]) { all, p in all.flatMap { m in [m] + p.styles.map { s in m.merging([p: s]) { $1 } } } } as [[Look.Part: Look.Style]]
var other = full; other.cpu = 100; other.ram = 0; other.down = 99.9e6; other.up = 0
for icon in Look.Icon.allCases { for (i, styles) in mixes.enumerated() {
    let look = Look(styles, icon), im = StatusImage.make(look, full, face: face), w = im.size.width
    if StatusImage.make(look, other, face: face).size.width != w { check(false, "\(look) moves as the numbers change") }
    if w < 18 || w > 330 { check(false, "\(look) is \(w) wide") }
    // Every fourth mix is drawn too, moving on by one with each icon: all the pieces, in a few seconds.
    if (i + drawn / mixes.count) % 4 == 0, ink(StatusImage.png(look, full, face: face, dark: i % 8 < 4, scale: 1), { 0..<$0 }) < 12 { check(false, "\(look) is empty") }
    drawn += 1
} }
check(mixes.count == 768 && drawn == 3072, "every mix has a width that holds still")
check(StatusImage.make(Look([:], .none), full).size.width == StatusImage.glyphWidth, "no icon and no part: still something to press")
let alone = { (p: Look.Part, s: Look.Style) in StatusImage.make(Look([p: s], .none), full).size.width }
check(StatusImage.make(mix, full, face: face).size.width == 24 + alone(.mac, .bar) + alone(.wait, .short) + alone(.disk, .num) + 18, "a mix is its pieces side by side")
for i in Look.Icon.allCases { check(StatusImage.make(Look([:], i), full, face: face, iconOnly: true).size.width >= 24, "\(i) has a picture to choose it by") }
let usual = Look([.mac, .claude])
check(StatusImage.make(usual, full).isTemplate, "macOS tints the usual item")
var hot = full; hot.hot = true
check(!StatusImage.make(usual, hot).isTemplate && StatusImage.make(Look([.claude]), hot).isTemplate, "red only where CPU and RAM show")
var alarm = full; alarm.badge!.alertLevel = "bang"
check(StatusImage.make(usual, alarm).size.width == StatusImage.make(usual, full).size.width + 9, "an alert makes room for its mark")
check(!StatusImage.make(usual, alarm).isTemplate && StatusImage.make(Look([.mac]), alarm).isTemplate, "no alert where the quota is hidden")
var off = full; off.badge = nil
check(StatusImage.make(usual, off).size == StatusImage.make(Look([.mac]), full).size, "NOW off: its parts leave no hole")
check(StatusImage.make(Look([.claude, .wait], .none), off).size.width == StatusImage.glyphWidth, "nothing left to show: the glyph")
check(!StatusImage.make(Look([.mac], .face), full, face: face).isTemplate, "the face keeps its colours")
check(StatusImage.make(Look([], .face), full, face: face).size.width == 18, "the face alone")

if let i = CommandLine.arguments.firstIndex(of: "--shots") {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    for (id, look) in Look.sets { try? StatusImage.png(look, full, face: face, dark: false, scale: 6)?.write(to: dir.appendingPathComponent("bar-\(id).png")) }
    for s in [Look.Style.num, .bar, .short] { try? StatusImage.png(Look(Look.Part.allCases, .hug, s), full, dark: false, scale: 6)?.write(to: dir.appendingPathComponent("bar-all-\(s.rawValue).png")) }
}
print("Menu bar: \(passed) passed, \(failed) wrong")
exit(failed == 0 ? 0 : 1)
