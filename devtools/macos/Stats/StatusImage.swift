import AppKit
import os

/// Menu bar image for Dev Buddy, drawn as MenuBarLook says. As it comes:
///   {  CPU  11%  |  CLAUDE  }
///   {  RAM  82%  |  11%·41% }
/// With nothing to show it is the `{…}` glyph alone.
/// Normal: template image → macOS tints it like system menu bar icons.
/// Each part has a `Level` of its own, the same one as on the pages: amber or red, always with a small "!" beside it.
/// The room for that sign is always kept, so a part never gets wider when it warns.
/// The Claude bar has a red line where the week is now: fill short of it is quota to spare, past it is too fast.
/// Sitting too long is not shown here: the buddy says it, and the tooltip.
/// Any of these, or the buddy's face, makes the image non-template; it is then drawn with dynamic colours that resolve in the menu bar.
enum StatusImage {
    /// What there is to show. `badge` nil: NOW is off, and its parts are left out.
    struct Reading {
        var cpu: Double?, ram: Double?, cpuLevel = Level.normal, ramLevel = Level.normal
        var badge: NowBadge?
        /// Bytes a second, and bytes left on the disk.
        var down: Double?, up: Double?, free: Double?, full: Double?
        var diskLevel: Level { LiveLimits.now.disk.level(full) }
    }

    /// Everything `make` and the tooltip show of a reading, as shown: two readings with the same one look the same. `reading`
    /// is what to draw, with the CPU and memory at the whole percent that the number says.
    struct Shown: Equatable {
        let look: MenuBarLook, cpu: Double?, ram: Double?, levels: [Level], badge: NowBadge?, down: String, up: String, free: String, full: Double?
        let more: [String]   // the buddy's portrait, the shortcut, the language
        init(_ look: MenuBarLook, _ r: Reading, more: [String]) {
            self.look = look; self.more = more
            let net = look.has(.net), disk = look.has(.disk)
            (cpu, ram) = (r.cpu?.rounded(), r.ram?.rounded())
            levels = [r.cpuLevel, r.ramLevel, disk ? r.diskLevel : .normal]
            badge = r.badge
            (down, up) = net ? (amount(r.down), amount(r.up)) : ("", "")
            (free, full) = disk ? (amount(r.free), r.full?.rounded()) : ("", nil)
        }
        /// The same but for how much this Mac's numbers are. A number that appears or goes is not the same.
        func onlyNumbersDiffer(from o: Shown) -> Bool {
            func there(_ s: Shown) -> [Bool] { [s.cpu != nil, s.ram != nil, s.full != nil] + [s.down, s.up, s.free].map { $0 != StatusImage.amount(nil) } }
            return look == o.look && levels == o.levels && badge == o.badge && more == o.more && there(self) == there(o)
        }
    }

    /// Seconds a number stays, about: each change makes macOS draw the item and the bar again, and nobody reads them faster.
    static let pace = 5.0
    /// Whether the item is drawn again now. `was`: what it shows, drawn `ago` seconds ago. `every`: how often the Mac is measured.
    /// A level, its colour, Claude's part, the look, the language and the buddy never wait.
    static func isDue(_ new: Shown, was: Shown?, ago: Double, every: Double) -> Bool {
        guard let was, ago < 60 else { return true }   // once a minute whatever happens, in case macOS changed around it
        if new == was { return false }
        return !new.onlyNumbersDiffer(from: was) || every >= pace || ago >= pace - 0.4   // a tick may come a little early
    }

    static let height: CGFloat = 18
    /// Width of the `{…}` glyph shown alone.
    static let glyphWidth: CGFloat = 20
    /// One brace: half of the `curlybraces` symbol (15 pt wide at 13 pt).
    static let braceWidth: CGFloat = 8
    /// Space between a brace and what it holds.
    static let bracePad: CGFloat = 2
    /// Space around the thin divider between two parts.
    static let gap: CGFloat = 9
    /// Room for the "!" of a part that warns, kept while it does not.
    static let signRoom: CGFloat = 3

    static let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .bold)
    static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .bold)
    static let largeFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)

    private struct Words: Hashable { let text: String, font: ObjectIdentifier, kern: CGFloat }
    private static let widths = OSAllocatedUnfairLock(initialState: [Words: CGFloat]())
    /// Measured once for each text: the same few labels and numbers come back all day.
    private static func wide(_ t: String, _ f: NSFont, kern: CGFloat = 0) -> CGFloat {
        let key = Words(text: t, font: ObjectIdentifier(f), kern: kern)   // the three fonts above live as long as the app
        if let w = widths.withLock({ $0[key] }) { return w }
        let w = (t as NSString).size(withAttributes: [.font: f, .kern: kern]).width
        widths.withLock { if $0.count > 400 { $0.removeAll() }; $0[key] = w }
        return w
    }

    /// "12 KB", "0.5 MB", "120 MB"; short: "12K", "0.5M". 1000-based like Finder.
    static func amount(_ v: Double?, short: Bool = false) -> String {
        guard let v else { return "–" }
        var n = max(v, 0) / 1000, i = 0
        while n >= 999.5, i < 3 { n /= 1000; i += 1 }
        let t = i > 0 && n < 99.95 ? String(format: "%.1f", n) : "\(Int(n.rounded()))"
        return (Lang.current == .vi ? t.replacingOccurrences(of: ".", with: ",") : t) + (short ? "" : " ") + ["K", "M", "G", "T"][i] + (short ? "" : "B")
    }

    /// One part: its width, and how it is drawn from `x`. Widths hold the widest value, so the item does not move as numbers change.
    private struct Cell { var width: CGFloat; var coloured = false; var draw: (_ x: CGFloat, _ ink: NSColor) -> Void }

    private static func text(_ t: String, _ x: CGFloat, _ y: CGFloat, _ f: NSFont, _ c: NSColor, kern: CGFloat = 0, end: Bool = false) {
        let s = NSAttributedString(string: t, attributes: [.font: f, .foregroundColor: c, .kern: kern])
        s.draw(at: NSPoint(x: end ? x - s.size().width : x, y: y))
    }
    /// Colours of the bars alone: a filled bar in the text's amber or red glares, most of all on a dark menu bar. Text and "!" are thin and keep `Tones`.
    /// The line of the week is a mark, not an alarm, so it is thin and in a softened red.
    struct Paint {
        var warm: NSColor, hot: NSColor, line: NSColor
        init(warm: (Int, Int), hot: (Int, Int), line: (Int, Int)) { (self.warm, self.hot, self.line) = (Paint.dyn(warm), Paint.dyn(hot), Paint.dyn(line)) }
        /// (on a light menu bar, on a dark one)
        private static func dyn(_ c: (Int, Int)) -> NSColor {
            let of = { (v: Int) in NSColor(srgbRed: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
            let light = of(c.0), dark = of(c.1)
            return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
        }
    }
    static let paint = Paint(warm: (0xB87A45, 0xB98D52), hot: (0xC25A55, 0xC4635E), line: (0xCC5A55, 0xD0635D))
    private static func tint(_ l: Level, _ ink: NSColor) -> NSColor { l == .hot ? Tones.crit : l == .warm ? Tones.warn : ink }
    /// Not simply alpha 1 when nothing fades: labelColor has an alpha of its own.
    private static func faded(_ c: NSColor, _ fade: CGFloat) -> NSColor { fade < 1 ? c.withAlphaComponent(fade) : c }
    /// The "!" that goes with a colour, 1.4 wide, standing on `base`. A path: a glyph this small comes out blurred.
    private static func sign(_ l: Level, _ x: CGFloat, _ base: CGFloat, fade: CGFloat = 1) {
        guard l != .normal else { return }
        tint(l, .black).withAlphaComponent(fade).setFill()
        for (y, h) in [(0, 1.4), (2.2, 3.5)] as [(CGFloat, CGFloat)] { NSBezierPath(roundedRect: NSRect(x: x, y: base + y, width: 1.4, height: h), xRadius: 0.5, yRadius: 0.5).fill() }
    }
    /// Where the line of the week stands on a bar `w` wide: its middle, never off the ends.
    static func weekLine(_ elapsed: Double, _ w: CGFloat) -> CGFloat { min(max(CGFloat(elapsed) * w, 0.5), w - 0.5) }
    /// `now` (0 to 1): a thin red line there, a little taller than the bar, on whole pixels. The bar stops short of it on both sides, so the line is seen
    /// on the filled part, on the empty part and on a bar that is red itself.
    private static func meter(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ percent: Double, _ level: Level, _ ink: NSColor, now: Double? = nil, fade: CGFloat = 1) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if let now {
            let line = NSRect(x: ((x + weekLine(now, w) - 0.5) * 2).rounded() / 2, y: ((y - 0.75) * 2).rounded() / 2, width: 1, height: 6)
            paint.line.withAlphaComponent(fade).setFill()
            line.fill()
            let left = NSRect(x: x, y: y, width: max(line.minX - 1 - x, 0), height: 4.5), from = line.maxX + 1
            let clip = NSBezierPath(rect: left)
            clip.appendRect(NSRect(x: from, y: y, width: max(x + w - from, 0), height: 4.5))
            clip.addClip()
        }
        ink.withAlphaComponent(0.28 * fade).setFill()   // the empty part is never tinted
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: 4.5), xRadius: 2.25, yRadius: 2.25).fill()
        guard percent > 0 else { return }
        faded(level == .hot ? paint.hot : level == .warm ? paint.warm : ink, fade).setFill()
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: max(4.5, w * min(percent, 100) / 100), height: 4.5), xRadius: 2.25, yRadius: 2.25).fill()
    }
    /// The same level in separate blocks 3 wide and 5 high with a gap of 1, all on whole points, so they are sharp on a plain
    /// screen too. The colours are the bar's.
    private static func blocks(_ x: CGFloat, _ y: CGFloat, _ count: Int, _ percent: Double, _ level: Level, _ ink: NSColor) {
        let lit = litBlocks(percent / 100, of: count), on = level == .hot ? paint.hot : level == .warm ? paint.warm : ink
        for i in 0..<count {
            (i < lit ? on : ink.withAlphaComponent(0.28)).setFill()
            NSRect(x: x + CGFloat(i) * 4, y: y, width: 3, height: 5).fill()
        }
    }
    /// A small label over whatever `below` draws, and the sign of `level` after it.
    private static func labelled(_ label: String, width: CGFloat, dim: Bool = false, level: Level = .normal, _ below: @escaping (CGFloat, NSColor) -> Void) -> Cell {
        Cell(width: width, coloured: level != .normal) { x, ink in
            text(label, x, 8.5, labelFont, ink.withAlphaComponent(dim ? 0.3 : 0.6), kern: 0.6)
            sign(level, x + wide(label, labelFont, kern: 0.6) + 0.8, 10.3, fade: dim ? 0.4 : 1)
            below(x, ink)
        }
    }

    /// A part with its label over the bar: the percent stands at the end of the label's line, so the bar runs under both.
    private static var percentRoom: CGFloat { 3 + wide("100%", valueFont) }

    private static func cell(_ part: MenuBarLook.Part, _ style: MenuBarLook.Style, _ r: Reading, numbers: Bool) -> Cell? {
        let over = numbers ? percentRoom : 0
        switch part {
        case .mac:
            let cpu = r.cpu.map(Fmt.percent) ?? "–", ram = r.ram.map(Fmt.percent) ?? "–", hundred = wide("100%", valueFont)
            let label = max(wide("CPU", labelFont), wide("RAM", labelFont))
            let drawn = style == .bar || style == .block, beside = numbers && drawn ? ceil(3 + hundred) : 0   // the percent, right of the bar
            let w = style == .short ? ceil(hundred + signRoom) : drawn ? ceil(label + 4 + 26) + beside : ceil(label + 3 + hundred)
            return Cell(width: w, coloured: max(r.cpuLevel, r.ramLevel) != .normal) { x, ink in
                for (name, value, percent, level, y) in [("CPU", cpu, r.cpu, r.cpuLevel, 7.5), ("RAM", ram, r.ram, r.ramLevel, -1.5)] as [(String, String, Double?, Level, CGFloat)] {
                    let c = tint(level, ink), room = level == .normal ? 0 : signRoom   // a bar that warns gives its first points to the sign
                    if style != .short { text(name, x, y + 1, labelFont, ink) }
                    sign(level, style == .short ? x + w - wide(value, valueFont) - 2.4 : x + label + (drawn ? 3.6 : 0.8), y + 2.8)
                    if beside > 0 { text(value, x + w, y, valueFont, c, end: true) }
                    let end = x + w - beside
                    // Six blocks and the room of the sign are as wide as the bar, so blocks never move or shrink for it.
                    if style == .block { blocks(end - 23, y + 2.5, 6, percent ?? 0, level, ink) }
                    else if style == .bar { meter(end - 26 + room, y + 3.2, 26 - room, percent ?? 0, level, ink) } else { text(value, x + w, y, valueFont, c, end: true) }
                }
            }
        case .claude:
            guard let q = r.badge else { return nil }
            let dim = q.dim, level = q.weekLevel, fade: CGFloat = dim ? 0.4 : 1
            let paint = { (ink: NSColor) in faded(tint(level, ink), fade) }
            var c: Cell
            if style == .short {
                let v = q.weekUsed.map(Fmt.percent) ?? "—"
                let w = wide(v, largeFont)
                c = Cell(width: ceil(w + signRoom) + 1, coloured: level != .normal) { x, ink in
                    text(v, x, 1.5, largeFont, paint(ink))
                    sign(level, x + w + 0.8, 4.5, fade: fade)
                }
            } else {
                // Never narrower than the label, so "—·—" while the server is down keeps its width.
                let w = ceil(max(wide(q.quotaText, valueFont), wide("CLAUDE", labelFont, kern: 0.6) + signRoom + (style == .bar ? over : 0))), week = style == .bar && q.live && q.weekUsed != nil ? q.weekElapsed : nil
                c = labelled("CLAUDE", width: w + 1, dim: dim, level: level) { x, ink in
                    if style == .bar, numbers { text(q.weekUsed.map(Fmt.percent) ?? "—", x + w, 7.5, valueFont, paint(ink), end: true) }
                    if style == .bar { meter(x, 1.7, w, q.weekUsed ?? 0, level, ink, now: week, fade: fade) } else { text(q.quotaText, x, -1.5, valueFont, paint(ink)) }
                }
            }
            if style == .bar, q.live, q.weekUsed != nil, q.weekElapsed != nil { c.coloured = true }
            return c
        case .wait:
            guard let q = r.badge else { return nil }
            let v = q.live ? "\(q.waiting)" : "—", label = L("WAITING", "CHỜ BẠN"), fade = { (ink: NSColor) in q.dim ? ink.withAlphaComponent(0.4) : ink }
            if style == .short {
                return Cell(width: max(20, ceil(wide(v, valueFont)) + 10)) { x, ink in
                    let c = fade(ink), w = max(20, ceil(wide(v, valueFont)) + 10)
                    let p = NSBezierPath(roundedRect: NSRect(x: x + 0.6, y: 2.6, width: w - 1.2, height: 12.8), xRadius: 3.5, yRadius: 3.5)
                    p.lineWidth = 1.2; c.setStroke(); p.stroke()
                    text(v, x + (w - wide(v, valueFont)) / 2, 3.3, valueFont, c)
                }
            }
            return labelled(label, width: ceil(wide(label, labelFont, kern: 0.6)), dim: q.dim) { x, ink in
                let c = fade(ink)
                guard style == .bar, q.live, (1...6).contains(q.waiting) else { return text(v, x, -1.5, valueFont, c) }
                c.setFill()
                for i in 0..<q.waiting { NSBezierPath(ovalIn: NSRect(x: x + CGFloat(i) * 6.2, y: 1.7, width: 4.6, height: 4.6)).fill() }
            }
        case .net:
            let short = style == .short, w = ceil(10 + max(wide(short ? "99.9M" : "99.9 MB", valueFont), wide(short ? "999K" : "999 KB", valueFont)))
            return Cell(width: w) { x, ink in
                for (arrow, v, y) in [("↓", r.down, 7.5), ("↑", r.up, -1.5)] as [(String, Double?, CGFloat)] {
                    text(arrow, x, y, valueFont, ink); text(amount(v, short: short), x + w, y, valueFont, ink, end: true)
                }
            }
        case .disk:
            let v = amount(r.free, short: style == .short)
            let level = r.diskLevel
            if style == .short {
                return Cell(width: ceil(wide(v, largeFont) + signRoom), coloured: level != .normal) { x, ink in
                    text(v, x, 1.5, largeFont, tint(level, ink))
                    sign(level, x + wide(v, largeFont) + 0.8, 4.5)
                }
            }
            let drawn = style == .bar || style == .block
            let label = drawn ? L("DISK", "Ổ ĐĨA") : L("DISK FREE", "CÒN TRỐNG"), least = ceil(max(wide(label, labelFont, kern: 0.6) + signRoom + (drawn ? over : 0), drawn ? 30 : wide(v, valueFont)))
            let w = drawn && numbers ? ((least + 1) / 4).rounded(.up) * 4 - 1 : least   // the last block ends where the number does
            return labelled(label, width: w, level: level) { x, ink in
                if drawn, numbers { text(r.full.map(Fmt.percent) ?? "–", x + w, 7.5, valueFont, tint(level, ink), end: true) }
                if style == .block { blocks(x, 1, Int((w + 1) / 4), r.full ?? 0, level, ink) } else if style == .bar { meter(x, 1.7, w, r.full ?? 0, level, ink) } else { text(v, x, -1.5, valueFont, tint(level, ink)) }
            }
        }
    }

    /// What the colours and the red line say, in words, for the tooltip.
    static func words(_ look: MenuBarLook, _ r: Reading) -> [String] {
        let q = look.has(.claude) ? r.badge : nil
        let parts = (look.has(.mac) ? [("CPU", r.cpuLevel), ("RAM", r.ramLevel)] : []) + [("Claude", q?.weekLevel ?? .normal)] + (look.has(.disk) ? [(L("Disk", "Ổ đĩa"), r.diskLevel)] : [])
        let bad = parts.filter { $0.1 != .normal }.map { "! \($0.0): " + ($0.1 == .hot ? L("Critical", "Nguy hiểm") : L("Needs attention", "Cần chú ý")) }
        guard let q, q.live, let used = q.weekUsed, let gone = q.weekElapsed else { return bad }
        let dash = look.styles[.claude] == .num && q.quotaText.hasPrefix("—") ? [L("— : no number for the 5 hours yet", "— : chưa có số liệu của khung 5 giờ")] : []
        return bad + dash + [L("Claude week: \(Fmt.percent(used)) used, \(Fmt.percent(gone * 100)) of the time gone", "Tuần Claude: đã dùng \(Fmt.percent(used)), đã qua \(Fmt.percent(gone * 100)) thời gian")]
    }

    /// Two faint lines in place of the parts, for the pictures of the icons on the page.
    private static let stand = Cell(width: 24) { x, ink in
        ink.withAlphaComponent(0.35).setFill()
        for (y, w) in [(10.5, 24.0), (4.0, 16.0)] { NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: 3.5), xRadius: 1.75, yRadius: 1.75).fill() }
    }

    /// `face`: the buddy, for the look that shows it. `plain`: colours that follow the appearance instead of a template, for the pictures of the page. `iconOnly`: the icon beside a stand-in for the parts.
    static func make(_ look: MenuBarLook, _ r: Reading, face: NSImage? = nil, plain: Bool = false, iconOnly: Bool = false) -> NSImage {
        let cells = iconOnly ? [stand] : look.parts.compactMap { p in cell(p, look.styles[p] ?? .num, r, numbers: look.numbers) }
        let icon: MenuBarLook.Icon = look.icon == .face && face == nil ? .lead : look.icon
        let start: CGFloat = switch icon { case .hug: braceWidth + bracePad; case .lead: 22; case .face: 24; case .none: 0 }
        let alone = cells.isEmpty && icon != .face
        let inner = cells.reduce(0) { $0 + $1.width } + gap * CGFloat(max(cells.count - 1, 0))
        let width = alone ? glyphWidth : cells.isEmpty ? height : start + inner + (icon == .hug ? braceWidth + bracePad : 0)
        let coloured = cells.contains { $0.coloured } || icon == .face
        // Template: black = full opacity, macOS tints it. Otherwise labelColor, resolved while the button draws.
        let template = !coloured && !plain, ink: NSColor = template ? .black : .labelColor
        func paint(_ rect: NSRect) {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular).applying(.init(paletteColors: [ink]))
            func symbol(_ name: String, _ draw: (NSImage, CGFloat) -> Void) {
                guard let g = NSImage(systemSymbolName: name, accessibilityDescription: "Dev Buddy")?.withSymbolConfiguration(config) else { return }
                draw(g, (rect.height - g.size.height) / 2)
            }
            if alone {   // nothing to show: the braces hold an ellipsis
                symbol("ellipsis.curlybraces") { g, y in g.draw(in: NSRect(x: (rect.width - g.size.width) / 2, y: y, width: g.size.width, height: g.size.height)) }
                return
            }
            switch icon {
            case .hug:   // `{` on the left and `}` on the right: each is one half of the curlybraces symbol, clipped
                symbol("curlybraces") { g, y in
                    for (clip, x) in [(NSRect(x: 0, y: 0, width: braceWidth, height: rect.height), CGFloat(0)),
                                      (NSRect(x: rect.width - braceWidth, y: 0, width: braceWidth, height: rect.height), rect.width - g.size.width)] {
                        NSGraphicsContext.saveGraphicsState()
                        clip.clip()
                        g.draw(in: NSRect(x: x, y: y, width: g.size.width, height: g.size.height))
                        NSGraphicsContext.restoreGraphicsState()
                    }
                }
            case .lead: symbol("curlybraces") { g, y in g.draw(in: NSRect(x: 0, y: y, width: g.size.width, height: g.size.height)) }
            case .face:
                if let f = face {
                    let k = min(height / f.size.width, height / f.size.height), s = NSSize(width: f.size.width * k, height: f.size.height * k)
                    f.draw(in: NSRect(x: (height - s.width) / 2, y: (height - s.height) / 2, width: s.width, height: s.height))
                }
            case .none: break
            }
            var x = start
            for (i, c) in cells.enumerated() {
                if i > 0 {   // same ink as the text, faint
                    ink.withAlphaComponent(0.3).setFill()
                    NSRect(x: x + (gap - 1) / 2, y: 3, width: 1, height: rect.height - 6).fill()
                    x += gap
                }
                c.draw(x, ink)
                x += c.width
            }
        }
        let once = DrawnOnce(follows: !template)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in once.draw(rect, paint); return true }
        image.isTemplate = template
        return image
    }

    /// The same drawing as a picture for the page, on a light or a dark menu bar.
    static func png(_ look: MenuBarLook, _ r: Reading, face: NSImage? = nil, dark: Bool, scale: CGFloat = 3, iconOnly: Bool = false) -> Data? {
        let im = make(look, r, face: face, plain: true, iconOnly: iconOnly)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(im.size.width * scale), pixelsHigh: Int(im.size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = im.size
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            im.draw(in: NSRect(origin: .zero, size: im.size))
            NSGraphicsContext.restoreGraphicsState()
        }
        return rep.representation(using: .png, properties: [:])
    }
}
