import AppKit

// The item in the menu bar: what is kept, the move from the two old switches, and every look drawn off screen.
// `run-menubar-tests --shots DIR` writes the ready-made ones as pictures.

var passed = 0, failed = 0
func check(_ ok: Bool, _ what: String, line: UInt = #line) {
    if ok { passed += 1 } else { failed += 1; print("  WRONG [line \(line)] \(what)") }
}
typealias Look = MenuBarLook

// MARK: The click that shuts the panel

check(IconPress.shutThePanel(closing: 100.02, pressed: 100) && IconPress.shutThePanel(closing: 99.98, pressed: 100), "shut by this very press, however long it is held: stays shut")
check(!IconPress.shutThePanel(closing: 99, pressed: 100), "shut a moment before: the next click opens it")
check(!IconPress.shutThePanel(closing: nil, pressed: 100), "never open yet: the first click opens it")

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
check(Set(Look.sets.map(\.id)).count == 7 && Look.sets.allSatisfy { s in Look.sets.filter { $0.look == s.look }.count == 1 }, "the ready-made ones are all different")

let blocky = Look(Look.Part.allCases, .hug, .block)
check(blocky.styles == [.mac: .block, .claude: .bar, .wait: .bar, .net: .num, .disk: .block], "blocks are for this Mac's numbers; Claude keeps its bar")
blocky.save(d)
check(Look.load(d) == blocky && Look.sets[0].look.styles.values.allSatisfy { $0 == .num }, "blocks are kept, and nobody gets them unasked")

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
    if w < 18 || w > 365 { check(false, "\(look) is \(w) wide") }
    // Every fourth mix is drawn too, moving on by one with each icon: all the pieces, in a few seconds.
    if (i + drawn / mixes.count) % 4 == 0, ink(StatusImage.png(look, full, face: face, dark: i % 8 < 4, scale: 1), { 0..<$0 }) < 12 { check(false, "\(look) is empty") }
    drawn += 1
} }
check(mixes.count == 1200 && drawn == 4800, "every mix has a width that holds still")
check(StatusImage.make(Look([:], .none), full).size.width == StatusImage.glyphWidth, "no icon and no part: still something to press")
let alone = { (p: Look.Part, s: Look.Style) in StatusImage.make(Look([p: s], .none), full).size.width }
check(StatusImage.make(mix, full, face: face).size.width == 24 + alone(.mac, .bar) + alone(.wait, .short) + alone(.disk, .num) + 18, "a mix is its pieces side by side")
for i in Look.Icon.allCases { check(StatusImage.make(Look([:], i), full, face: face, iconOnly: true).size.width >= 24, "\(i) has a picture to choose it by") }
let usual = Look([.mac, .claude])
check(StatusImage.make(usual, full).isTemplate, "macOS tints the usual item")
var hot = full; hot.cpuLevel = .hot
check(!StatusImage.make(usual, hot).isTemplate && StatusImage.make(Look([.claude]), hot).isTemplate, "red only where CPU and RAM show")

// MARK: Levels and the line of the week

let day = 864e5
check(Level.quota(used: 85, exhaustMs: nil, known: true, elapsed: 0.95) == .normal, "nearly used up on the last day is on time")
check(Level.quota(used: 60, exhaustMs: 2 * day, known: true, elapsed: 0.4) == .warm, "runs out before the reset")
check(Level.quota(used: 80, exhaustMs: 0.7 * day, known: true, elapsed: 0.4) == .hot, "gone today, days still to wait")
check(Level.quota(used: 97, exhaustMs: 0.2 * day, known: true, elapsed: 0.95) == .warm, "gone a few hours early is no disaster")
check(Level.quota(used: 100, exhaustMs: 0, known: true, elapsed: 0.99) == .hot && Level.quota(used: 100, exhaustMs: nil, known: false, elapsed: nil) == .hot, "used up")
check(Level.quota(used: 80, exhaustMs: nil, known: false, elapsed: nil) == .warm && Level.quota(used: 79, exhaustMs: nil, known: false, elapsed: 0.01) == .normal, "pace unknown: the percent decides")
check(Level.quota(used: nil, exhaustMs: 1, known: true, elapsed: 0.5) == .normal && NowBadge().weekLevel == .normal, "nothing read: no verdict")
for (v, want) in [(79.9, Level.normal), (80, .warm), (90, .hot)] { check(StatusImage.Reading(full: v).diskLevel == want, "disk at \(v)") }
LiveLimits.now.disk = .init(warn: 60, bad: 64)
check(StatusImage.Reading(full: 65).diskLevel == .hot && !StatusImage.make(Look([.disk]), full).isTemplate, "the disk follows the limits a person set")
LiveLimits.now.disk.on = false
check(StatusImage.Reading(full: 99).diskLevel == .normal, "and stays plain when they are off")
LiveLimits.now = .standard

/// `full` with the levels of CPU, RAM, disk and Claude set one by one, and the week at `at`.
func state(_ cpu: Level = .normal, _ ram: Level = .normal, disk: Level = .normal, claude: Level = .normal, at: Double? = nil, used: Double = 41) -> StatusImage.Reading {
    var r = full; r.cpuLevel = cpu; r.ramLevel = ram; r.full = disk == .hot ? 94 : disk == .warm ? 84 : 65
    r.badge!.weekUsed = used; r.badge!.quotaText = "11%·\(Int(used))%"; r.badge!.weekKnown = true; r.badge!.weekElapsed = at
    r.badge!.weekExhaustMs = claude == .hot ? 0.5 * day : claude == .warm ? 2 * day : nil
    return r
}
enum Ink { case red, amber }
/// The columns of every pixel of that colour, at three pixels a point. By hue: a PNG comes back in another colour space.
func paint(_ look: Look, _ r: StatusImage.Reading, _ c: Ink, dark: Bool = false) -> [Int] {
    guard let png = StatusImage.png(look, r, dark: dark), let b = NSBitmapImageRep(data: png) else { return [] }
    return (0..<b.pixelsWide).flatMap { x in (0..<b.pixelsHigh).compactMap { y in
        guard let p = b.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), p.alphaComponent > 0.5, p.saturationComponent > 0.4 else { return nil }
        let hue = p.hueComponent * 360, red = hue < 14 || hue > 346
        return (c == .red ? red : hue > 18 && hue < 48) ? x : nil
    } }
}
for style in [Look.Style.num, .bar, .block, .short] {
    for (part, warm, hot) in [(Look.Part.mac, state(.warm), state(.hot)), (.mac, state(.normal, .warm), state(.normal, .hot)), (.disk, state(disk: .warm), state(disk: .hot)), (.claude, state(claude: .warm, at: 0.3), state(claude: .hot, at: 0.3))] {
        let look = Look([part], .hug, style), calm = StatusImage.make(look, state(at: 0.3)).size
        check(StatusImage.make(look, warm).size == calm && StatusImage.make(look, hot).size == calm, "\(part) \(style): as wide when it warns")
        check(!StatusImage.make(look, warm).isTemplate && !StatusImage.make(look, hot).isTemplate, "\(part) \(style): in colour")
        for dark in [false, true] {
            check(!paint(look, warm, Ink.amber, dark: dark).isEmpty && paint(look, state(), Ink.amber, dark: dark).isEmpty, "\(part) \(style): amber only when it warns")
            check(paint(look, hot, Ink.red, dark: dark).count > paint(look, warm, Ink.red, dark: dark).count + 8, "\(part) \(style): red when it is dangerous")
        }
    }
}
check(paint(Look([.mac], .none, .bar), state(.hot), Ink.amber).isEmpty && !paint(Look([.mac], .none, .bar), state(.hot, .warm), Ink.amber).isEmpty, "CPU and RAM warn on their own")
let week = Look([.claude], .none, .bar)
for at in [0, 0.1, 0.5, 0.9, 1.0] { for used in [3.0, 41, 97] {
    let weekW = StatusImage.make(week, state(used: used)).size.width - 1, xs = paint(week, state(at: at, used: used), Ink.red), mid = StatusImage.weekLine(at, weekW) * 3
    check(!xs.isEmpty && xs.allSatisfy { abs(CGFloat($0) + 0.5 - mid) <= 3 }, "the line is at \(at) with \(used)% used")
    check(StatusImage.make(week, state(at: at, used: used)).size.width == weekW + 1, "the line takes no room")
} }
/// The colour in the middle of the bar of `week`, at `x` points.
func onBar(_ r: StatusImage.Reading, _ x: CGFloat, dark: Bool) -> NSColor? {
    StatusImage.png(week, r, dark: dark).flatMap(NSBitmapImageRep.init(data:))?.colorAt(x: Int(x * 3), y: Int((StatusImage.height - 4) * 3))?.usingColorSpace(.sRGB)
}
func light(_ c: NSColor) -> CGFloat {
    let s = c.usingColorSpace(.sRGB)!, l = [s.redComponent, s.greenComponent, s.blueComponent].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
    return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
}
for dark in [false, true] {
    NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        let p = StatusImage.paint, back = light(NSColor(srgbRed: dark ? 0.13 : 0.95, green: dark ? 0.13 : 0.95, blue: dark ? 0.13 : 0.95, alpha: 1))
        for (n, c) in [("amber", p.warm), ("red", p.hot), ("line", p.line)] {
            let l = light(c), ratio = (max(l, back) + 0.05) / (min(l, back) + 0.05)
            check(ratio >= 3, "\(n) stands out from the menu bar, dark \(dark): \(ratio)")
        }
        for (n, soft, loud) in [("amber", p.warm, Tones.warn), ("red", p.hot, Tones.crit), ("line", p.line, Tones.crit)] {
            check(soft.usingColorSpace(.sRGB)!.saturationComponent < loud.usingColorSpace(.sRGB)!.saturationComponent, "\(n) is softer than the text, dark \(dark)")
        }
    }
    let r = state(claude: .hot, at: 0.4, used: 70), w = StatusImage.make(week, r).size.width - 1, line = StatusImage.weekLine(0.4, w)
    check((onBar(r, w * 0.85, dark: dark)?.saturationComponent ?? 1) < 0.1, "the empty part of a red bar is not tinted, dark \(dark)")
    let clear = { (from: CGFloat) in (0..<6).contains { (onBar(r, from + CGFloat($0) / 3, dark: dark)?.alphaComponent ?? 1) < 0.1 } }   // two points to look in: the line stands on whole pixels
    check(clear(line - 2.1) && clear(line + 0.4) && (onBar(r, line, dark: dark)?.alphaComponent ?? 0) > 0.9, "a gap on both sides of the line on a red bar, dark \(dark)")
}
check(StatusImage.make(week, state()).isTemplate, "week unknown: no line")
var down = state(at: 0.5); down.badge!.live = false
check(StatusImage.make(week, down).isTemplate && StatusImage.words(week, down).isEmpty, "server down: no line, no words")
check(StatusImage.make(Look([.claude]), state(at: 0.5)).isTemplate, "the line belongs to the bar")
check(StatusImage.words(Look([.mac, .claude, .disk]), state(.hot, .warm, disk: .warm, at: 0.5)).count == 4 && StatusImage.words(Look([.net]), state(.hot)).isEmpty, "the tooltip says it in words, for what shows")
var alarm = full; alarm.badge!.alertLevel = "bang"
check(Look.Icon.allCases.allSatisfy { i in [Look.Style.num, .bar, .short].allSatisfy { s in
    StatusImage.png(Look([.claude], i, s), alarm, dark: false) == StatusImage.png(Look([.claude], i, s), full, dark: false)
} }, "sitting too long changes nothing in the menu bar")
var dashed = state(at: 0.5); dashed.badge!.quotaText = "—·74%"
check(StatusImage.words(Look([.claude]), dashed).contains { $0.hasPrefix("— :") } && !StatusImage.words(Look([.claude: .bar], .none), dashed).contains { $0.hasPrefix("— :") }, "the dash is explained where it shows")
var off = full; off.badge = nil
check(StatusImage.make(usual, off).size == StatusImage.make(Look([.mac]), full).size, "NOW off: its parts leave no hole")
check(StatusImage.make(Look([.claude, .wait], .none), off).size.width == StatusImage.glyphWidth, "nothing left to show: the glyph")
check(!StatusImage.make(Look([.mac], .face), full, face: face).isTemplate, "the face keeps its colours")
check(StatusImage.make(Look([], .face), full, face: face).size.width == 18, "the face alone")

// The percent beside a bar or blocks.
for (part, style) in [(Look.Part.mac, Look.Style.bar), (.mac, .block), (.claude, .bar), (.disk, .bar), (.disk, .block)] {
    let with = Look([part], .none, style); var bare = with; bare.numbers = false
    check(StatusImage.make(with, full).size.width > StatusImage.make(bare, full).size.width, "\(part) \(style): the percent has its room")
    check(ink(StatusImage.png(with, full, dark: false), { 0..<$0 }) > ink(StatusImage.png(bare, full, dark: false), { 0..<$0 }) + 60, "\(part) \(style): and is written")
    bare.save(d)
    check(!Look.load(d).numbers && Look.load(d) == bare, "\(part) \(style): switched off, it stays off")
}
for style in [Look.Style.num, .short] {
    let a = Look(Look.Part.allCases, .hug, style); var b = a; b.numbers = false
    check(StatusImage.png(a, full, dark: false) == StatusImage.png(b, full, dark: false), "\(style) does not change with it")
}
d.set(["parts": ["mac"], "icon": "none", "styles": ["mac": "block"]], forKey: Look.key)
check(Look.load(d).numbers, "a look kept before this choice gets the percent")
d.removePersistentDomain(forName: name)

// Blocks: whole points, so on a plain screen every pixel is a block or a gap, and no wider than the bar.
for part in [Look.Part.mac, .disk] {
    check(alone(part, .block) == alone(part, .bar), "\(part): blocks are as wide as the bar")
}
/// The strength of each pixel in a row of the picture, `up` points from the bottom, on a plain screen.
func across(_ look: Look, _ r: StatusImage.Reading, _ up: Int, dark: Bool = false) -> [CGFloat] {
    StatusImage.png(look, r, dark: dark, scale: 1).flatMap(NSBitmapImageRep.init(data:)).map { b in (0..<b.pixelsWide).map { b.colorAt(x: $0, y: b.pixelsHigh - 1 - up)?.alphaComponent ?? 0 } } ?? []
}
var nicks = Look([.mac], .none, .block)
nicks.numbers = false
for (percent, lit) in [(0.0, 0), (3, 1), (50, 3), (82, 5), (99, 5), (100, 6)] {
    var r = full; r.ram = percent
    let row = Array(across(nicks, r, 3).suffix(23))
    check((0..<23).allSatisfy { i in i % 4 == 3 ? row[i] < 0.02 : (row[i] > 0.5) == (i / 4 < lit) && row[i] > 0.1 }, "\(percent)%: \(lit) of 6 blocks, sharp gaps: \(row)")
}
for y in [1, 5, 10, 14] { check(across(nicks, full, y).suffix(23).first! > 0.5, "a block fills whole points up to its edge, at \(y)") }
for y in [0, 6, 9, 15] { check((across(nicks, full, y).suffix(23).max() ?? 1) < 0.02, "and stops there, at \(y)") }
check(paint(nicks, state(.hot), Ink.amber).isEmpty && !paint(nicks, state(.hot, .warm), Ink.amber).isEmpty, "in blocks too, CPU and RAM warn on their own")

// The item is drawn again only when `Shown` differs: equal ones must be the same picture, and what changes the picture must differ.
do {
    let look = Look(Look.Part.allCases, .hug, .bar), base = state(.normal)
    func shown(_ r: StatusImage.Reading, _ l: Look = look, _ more: [String] = []) -> StatusImage.Shown { StatusImage.Shown(l, r, more: more) }
    func pixels(_ r: StatusImage.Reading) -> Data? {
        var r = r; let s = shown(r); (r.cpu, r.ram) = (s.cpu, s.ram)
        return StatusImage.png(look, r, dark: false)
    }
    var a = base, b = base
    a.cpu = 41.6; b.cpu = 42.4; a.ram = 60.6; b.ram = 61.4; a.down = 1_230_000; b.down = 1_234_000
    check(shown(a) == shown(b) && pixels(a) == pixels(b), "the same whole percent and the same words: the same picture")
    let changes: [(String, (inout StatusImage.Reading) -> Void)] = [
        ("cpu", { $0.cpu = 77 }), ("ram", { $0.ram = 12 }), ("cpu level", { $0.cpuLevel = .hot }), ("ram level", { $0.ramLevel = .warm }), ("speed", { $0.down = 9_900_000 }),
        ("disk", { $0.full = 97 }), ("quota", { $0.badge?.weekUsed = 99 }), ("week", { $0.badge?.weekElapsed = 0.1 }), ("waiting", { $0.badge?.waiting = 5 }),
        ("stale", { $0.badge?.fresh = false }), ("sitting", { $0.badge?.alertLevel = "bang" }), ("server off", { $0.badge = nil })]
    for (name, change) in changes {
        var r = full; change(&r)
        check(shown(r) != shown(full), "\(name) is drawn again")
    }
    check(shown(base, Look([.mac], .none, .num)) != shown(base) && shown(base, look, ["vi"]) != shown(base, look, ["en"]), "another look or language is drawn again")
}

// MARK: The same pixels as before, drawn once

/// What macOS does with the item, without a window: at 1x as a button's picture. A button without a window knows no other scale,
/// so at 2x the image is drawn by itself, as the button does it on such a screen.
func asked(_ im: NSImage, _ appearance: NSAppearance.Name, _ scale: CGFloat) -> [UInt8] {
    let w = Int(im.size.width * scale), h = Int(im.size.height * scale)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32) else { return [] }
    rep.size = im.size
    if scale != 1 {
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            im.draw(in: NSRect(origin: .zero, size: im.size))
            NSGraphicsContext.restoreGraphicsState()
        }
        return Array(UnsafeBufferPointer(start: rep.bitmapData, count: w * 4 * h))
    }
    let b = NSButton(frame: NSRect(origin: .zero, size: im.size))
    b.isBordered = false; b.imagePosition = .imageOnly; b.image = im; b.appearance = NSAppearance(named: appearance)
    b.cacheDisplay(in: b.bounds, to: rep)
    return Array(UnsafeBufferPointer(start: rep.bitmapData, count: w * 4 * h))
}
let bars: [NSAppearance.Name] = [.aqua, .darkAqua, .vibrantLight, .vibrantDark, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]
do {
    let readings = [("calm", full), ("warm", state(.warm, .hot, disk: .warm, claude: .warm, at: 0.3)), ("hot", state(.hot, .normal, disk: .hot, claude: .hot, at: 0.8, used: 90)), ("down", down)]
    var looks = Look.sets.map(\.look) + Look.Icon.allCases.flatMap { i in [Look.Style.num, .bar, .block, .short].map { Look(Look.Part.allCases, i, $0) } }
    for p in Look.Part.allCases { for s in p.styles { for on in [true, false] { var l = Look([p: s], .lead); l.numbers = on; looks.append(l) } } }
    var compared = 0, empty = 0, wrong: [String] = []
    for look in looks { for (name, r) in readings {
        let new = StatusImage.make(look, r, face: face), was = OldStatusImage.make(look, r, face: face)
        if new.size != was.size || new.isTemplate != was.isTemplate { wrong.append("\(name) \(look): size or template") }
        for (i, bar) in bars.enumerated() where i < 2 || compared % 5 == 0 { for scale in [1.0, 2.0] as [CGFloat] {
            let a = asked(new, bar, scale)
            if a != asked(was, bar, scale) || a != asked(new, bar, scale) { wrong.append("\(name) \(look) \(bar.rawValue) at \(scale)x") }
            if !a.contains(where: { $0 != 0 }) { empty += 1 }
            compared += 1
        } }
        for dark in [false, true] { for scale in [1.0, 2.0] as [CGFloat] {
            if StatusImage.png(look, r, face: face, dark: dark, scale: scale) != OldStatusImage.png(look, r, face: face, dark: dark, scale: scale) { wrong.append("\(name) \(look) page, dark \(dark) at \(scale)x") }
            compared += 1
        } }
    } }
    check(wrong.isEmpty, "\(wrong.count) pictures changed: \(wrong.prefix(5))")
    check(empty == 0 && compared > 1000, "\(compared) pictures were held against the old ones, \(empty) of them empty")

    // One picture on all of them in turn, as when the Mac goes dark or the bar moves to another screen.
    let one = StatusImage.make(usual, hot, face: face)
    let turns = [(NSAppearance.Name.aqua, 1.0), (.darkAqua, 1.0), (.darkAqua, 2.0), (.aqua, 2.0), (.aqua, 1.0)] as [(NSAppearance.Name, CGFloat)]
    check(turns.allSatisfy { asked(one, $0, $1) == asked(OldStatusImage.make(usual, hot, face: face), $0, $1) }, "the same image follows light, dark and the scale of the screen")
    check(asked(one, .aqua, 1) != asked(one, .darkAqua, 1), "and they do look different")

    // How often it is really drawn.
    func count(_ follows: Bool, _ ways: [(NSAppearance.Name, CGFloat)]) -> Int {
        let once = DrawnOnce(follows: follows), im = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { r in once.draw(r) { NSColor.labelColor.setFill(); $0.fill() }; return true }
        for (a, s) in ways { _ = asked(im, a, s); im.recache() }
        return once.times
    }
    check(count(true, [(.aqua, 2), (.aqua, 2), (.aqua, 2)]) == 1, "asked three times, drawn once")
    check(count(true, [(.aqua, 2), (.darkAqua, 2), (.aqua, 1), (.aqua, 2)]) == 3, "once more for dark and for another scale")
    var scales: [CGFloat] = []
    let seen = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in scales.append(NSGraphicsContext.current!.cgContext.ctm.a); return true }
    for s in [1.0, 2.0] as [CGFloat] { _ = asked(seen, .aqua, s); seen.recache() }
    check(scales == [1, 2], "these are both kinds of screen: \(scales)")
    check(count(false, [(.aqua, 2), (.darkAqua, 2)]) == 1, "a template is the same in both")
}

// MARK: How often the numbers change

do {
    func shown(_ r: StatusImage.Reading, _ look: Look = usual, _ more: [String] = ["archi", "en"]) -> StatusImage.Shown { StatusImage.Shown(look, r, more: more) }
    func due(_ r: StatusImage.Reading, _ ago: Double, every: Double = 2, look: Look = usual, more: [String] = ["archi", "en"], was: StatusImage.Reading = full) -> Bool {
        StatusImage.isDue(shown(r, look, more), was: shown(was), ago: ago, every: every)
    }
    var busy = full; busy.cpu = 64; busy.ram = 70
    check(!due(busy, 2) && !due(busy, 4) && due(busy, 6), "numbers alone: not at each reading, but after five seconds")
    check(due(busy, 4.7, every: 1) && !due(busy, 4.2, every: 1), "measured each second: the fifth one, early or not")
    check(due(busy, 4, every: 5) && due(busy, 5, every: 5), "a slower Scan Speed stays as it is")
    check(!due(full, 30) && due(full, 60), "nothing new: only once a minute")
    check(StatusImage.isDue(shown(full), was: nil, ago: 0, every: 2), "the first one at once")
    let now: [(String, (inout StatusImage.Reading) -> Void)] = [
        ("cpu level", { $0.cpuLevel = .hot }), ("ram level", { $0.ramLevel = .warm }), ("quota", { $0.badge?.quotaText = "12%·42%" }), ("waiting", { $0.badge?.waiting = 1 }),
        ("server gone", { $0.badge?.live = false }), ("NOW off", { $0.badge = nil }), ("a number that goes", { $0.cpu = nil })]
    for (name, change) in now {
        var r = busy; change(&r)
        check(due(r, 0.1), "\(name): at once")
        check(StatusImage.isDue(shown(busy), was: shown(r), ago: 0.1, every: 2), "\(name), and back: at once")
    }
    check(due(full, 0.1, look: Look([.mac], .lead)) && due(full, 0.1, more: ["cat", "en"]) && due(full, 0.1, more: ["archi", "vi"]), "the look, the buddy and the language: at once")
    let all = Look(Look.Part.allCases)
    var net = full; net.down = 9_900_000; net.free = 120e9; net.full = 66
    check(!StatusImage.isDue(shown(net, all), was: shown(full, all), ago: 2, every: 2) && StatusImage.isDue(shown(net, all), was: shown(full, all), ago: 6, every: 2), "speeds and disk wait too")
    net.full = 97
    check(StatusImage.isDue(shown(net, all), was: shown(full, all), ago: 0.1, every: 2) == (net.diskLevel != full.diskLevel), "unless the disk warns")
    // A minute of a busy Mac, measured every two seconds.
    var at = -100.0, was: StatusImage.Shown?, times = 0
    for s in stride(from: 0.0, to: 60, by: 2) {
        var r = full; r.cpu = 20 + s
        if StatusImage.isDue(shown(r), was: was, ago: s - at, every: 2) { was = shown(r); at = s; times += 1 }
    }
    check(times == 10, "ten pictures a minute instead of thirty: \(times)")
}

if let i = CommandLine.arguments.firstIndex(of: "--shots") {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    for (n, s) in [("retina", 2.0), ("plain", 1.0)] { for dark in [false, true] {
        try? StatusImage.png(Look([.mac: .bar, .claude: .num], .none), alarm, dark: dark, scale: s)?.write(to: dir.appendingPathComponent("bar-alert-\(n)-\(dark ? "dark" : "light").png"))
    } }
    for (id, look) in Look.sets { try? StatusImage.png(look, full, face: face, dark: false, scale: 6)?.write(to: dir.appendingPathComponent("bar-\(id).png")) }
    for on in [true, false] { for dark in [false, true] { for (n, s) in [("6x", 6.0), ("1x", 1.0)] { for style in [Look.Style.bar, .block] {
        var l = Look([.mac, .claude, .disk], .hug, style); l.numbers = on
        try? StatusImage.png(l, state(.warm, .hot, disk: .warm, at: 0.7), dark: dark, scale: s)?.write(to: dir.appendingPathComponent("pct-\(style)-\(on)-\(dark ? "dark" : "light")-\(n).png"))
    } } } }
    for s in [Look.Style.num, .bar, .short] { try? StatusImage.png(Look(Look.Part.allCases, .hug, s), full, dark: false, scale: 6)?.write(to: dir.appendingPathComponent("bar-all-\(s.rawValue).png")) }
}
print("Menu bar: \(passed) passed, \(failed) wrong")
exit(failed == 0 ? 0 : 1)
