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

let name = "devtools.menubar-test.\(ProcessInfo.processInfo.processIdentifier)", d = UserDefaults(suiteName: name)!
check(Look.load(d) == Look([.mac, .claude]) && Look.load(d).set == "now", "nothing kept: as it always was")
for (stats, quota, want) in [(true, false, [Look.Part.mac]), (false, true, [.claude]), (false, false, [])] {
    d.set(stats, forKey: Look.oldStats); d.set(quota, forKey: Look.oldQuota)
    check(Look.load(d) == Look(want), "old switches \(stats) \(quota) are kept")
}
Look([.disk, .mac], .face, .short).save(d)
check(Look.load(d) == Look([.mac, .disk], .face, .short), "saved and read back")
check(d.object(forKey: Look.oldStats) == nil && d.object(forKey: Look.oldQuota) == nil, "the old switches are gone after a save")
d.set(["parts": ["mac", "moon"], "icon": "x", "style": 3], forKey: Look.key)
check(Look.load(d) == Look([.mac]), "unknown values fall back")
check(Look([.disk, .claude, .mac]).parts == [.mac, .claude, .disk], "the order is fixed")
check(Look([], .none).icon == .hug, "nothing to show: the icon stays")
check(Look([.mac], .none).with(.mac, false).icon == .hug, "the last part taken off brings the icon back")
check(Look([.mac, .claude]).with(.claude, false).with(.claude, true).set == "now", "off and on again is the same look")
check(Set(Look.sets.map(\.id)).count == 6 && Look.sets.allSatisfy { $0.look.set == $0.id }, "the ready-made ones are all different")

d.removePersistentDomain(forName: name)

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
for icon in [Look.Icon.hug, .lead, .face, .none] { for style in [Look.Style.num, .bar, .short] { for bits in 0..<32 {
    let look = Look(Look.Part.allCases.enumerated().filter { bits >> $0.offset & 1 == 1 }.map(\.element), icon, style)
    let w = StatusImage.make(look, full, face: face).size.width
    var idle = full; idle.cpu = 100; idle.ram = 0; idle.down = 99.9e6; idle.up = 0
    if StatusImage.make(look, idle, face: face).size.width != w { check(false, "\(look) moves as the numbers change") }
    if w < 18 || w > 330 { check(false, "\(look) is \(w) wide") }
    if ink(StatusImage.png(look, full, face: face, dark: bits % 2 == 0), { 0..<$0 }) < 40 { check(false, "\(look) is empty") }
    drawn += 1
} } }
check(drawn == 384, "every look drawn")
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
