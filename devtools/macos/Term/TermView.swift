import AppKit
import QuartzCore

/// The terminal's colours: the ground and ink of Dev Buddy's theme, and the sixteen named ones for a dark or a light ground.
struct TermColours {
    var ground: NSColor, ink: NSColor, quiet: NSColor, accent: NSColor
    var dark: Bool
    /// A theme's own sixteen.
    var palette: [Int]?
    var named: [Int] { palette ?? (dark
        ? [0x3B4048, 0xF2837B, 0x86CF9E, 0xE3B866, 0x82AEEB, 0xCB9BE0, 0x6CC7CF, 0xC9CED6, 0x7F8895, 0xFF9C94, 0xA0E3B5, 0xF3CD85, 0xA2C6F7, 0xDDB6EE, 0x8FDDE3, 0xFFFFFF]
        : [0x24292F, 0xB3302A, 0x20703C, 0x8A5300, 0x1F5FAE, 0x84399B, 0x0B6C76, 0x5F6772, 0x66707C, 0xC2362B, 0x237A43, 0x8F5A0A, 0x2A6BC0, 0x9148A8, 0x0F7781, 0x1A1D21]) }
}

/// Draws one session and takes its keys. It keeps a copy of the rows on screen and draws only those that differ, at most once
/// for each picture the display shows, and not at all while nothing changes or nobody can see it.
final class TermView: NSView, NSTextInputClient {
    private(set) var session: TermSession?
    var colours: TermColours { didSet { colourCache = [:]; makeNamed(); redrawAll() } }
    /// Tells the window: scrolled back or not, and another number of rows or columns.
    var onScrolled: (Bool) -> Void = { _ in }
    var onSizeChange: () -> Void = {}
    var onFocus: () -> Void = {}
    /// The other screens that get what is typed here.
    var others: () -> [TermSession] = { [] }
    /// Words to mark on screen while the find bar is open.
    var marked = TermFind("") { didSet { redrawAll() } }
    /// The one match the find bar is on.
    var current: TermSelection? { didSet { redrawAll() } }

    static let pad: CGFloat = 10
    static let sizes: ClosedRange<CGFloat> = 9...24
    var fontSize: CGFloat { didSet { if fontSize != oldValue { makeFonts(); fit(); redrawAll() } } }

    init(colours: TermColours, fontSize: CGFloat) {
        self.colours = colours; self.fontSize = fontSize
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.isOpaque = true
        clipsToBounds = true
        makeNamed(); makeFonts()
        setAccessibilityElement(true)
        setAccessibilityRole(.textArea)
        setAccessibilityLabel(L("Terminal", "Cửa sổ lệnh"))
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { nil }
    deinit { shown.deallocate(); scratch.deallocate() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Letters

    private var fonts: [CTFont] = []   // plain, bold, italic, both; then whatever holds the characters those do not
    private var ascii: [[CGGlyph]] = []
    private struct Glyph { var font: Int, glyph: CGGlyph }
    private var glyphs: [UInt32: Glyph?] = [:]
    private(set) var cell = CGSize(width: 7, height: 15)
    private var baseline: CGFloat = 12

    private func makeFonts() {
        let plain = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular), bold = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold)
        let slant = NSFontManager.shared
        fonts = [plain, bold, slant.convert(plain, toHaveTrait: .italicFontMask), slant.convert(bold, toHaveTrait: .italicFontMask)].map { $0 as CTFont }
        ascii = fonts.map { f in
            var out = [CGGlyph](repeating: 0, count: 128)
            let chars = (0..<128).map { UniChar($0) }
            CTFontGetGlyphsForCharacters(f, chars, &out, 128)
            return out
        }
        glyphs = [:]
        var one = CGSize.zero, m = ascii[0][77]
        CTFontGetAdvancesForGlyphs(fonts[0], .horizontal, &m, &one, 1)
        let scale = window?.backingScaleFactor ?? 2
        let up = CTFontGetAscent(fonts[0]), down = CTFontGetDescent(fonts[0])
        // Whole pixels, so rows meet and every letter of a column looks the same.
        cell = CGSize(width: (one.width * scale).rounded() / scale, height: (up + down + CTFontGetLeading(fonts[0]) + 2).rounded(.up))
        baseline = ((cell.height - up - down) / 2 + up).rounded()
    }

    private func glyph(_ c: UInt32, _ style: Int) -> Glyph? {
        let key = c | UInt32(style) << 24
        if let known = glyphs[key] { return known }
        var found: Glyph?
        if let u = Unicode.Scalar(c) {
            let units = Array(String(u).utf16)
            var out = [CGGlyph](repeating: 0, count: units.count)
            if CTFontGetGlyphsForCharacters(fonts[style], units, &out, units.count) { found = Glyph(font: style, glyph: out[0]) } else {
                let other = CTFontCreateForString(fonts[style], String(u) as CFString, CFRange(location: 0, length: units.count))
                if CTFontGetGlyphsForCharacters(other, units, &out, units.count) {
                    let at = fonts.firstIndex { CFEqual($0, other) } ?? { fonts.append(other); return fonts.count - 1 }()
                    found = Glyph(font: at, glyph: out[0])
                }
            }
        }
        if glyphs.count > 8192 { glyphs = [:] }
        glyphs[key] = .some(found)
        return found
    }

    // MARK: - Colours

    private var named: [CGColor] = []
    private var colourCache: [UInt32: CGColor] = [:]
    private var ground = CGColor.black, ink = CGColor.white
    private static func rgb(_ v: Int) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }

    private func makeNamed() {
        ground = colours.ground.usingColorSpace(.sRGB)?.cgColor ?? .black
        ink = colours.ink.usingColorSpace(.sRGB)?.cgColor ?? .white
        let steps = [0, 95, 135, 175, 215, 255]
        named = colours.named.map(Self.rgb)
        for i in 0..<216 { named.append(Self.rgb(steps[i / 36] << 16 | steps[i / 6 % 6] << 8 | steps[i % 6])) }
        for i in 0..<24 { let g = 8 + i * 10; named.append(Self.rgb(g << 16 | g << 8 | g)) }
        layer?.backgroundColor = ground
    }
    private func paint(_ c: UInt32, _ standard: CGColor) -> CGColor {
        if c == 0 { return standard }
        if c & TermColour.palette != 0 { return named[Int(c & 255)] }
        if let k = colourCache[c] { return k }
        if colourCache.count > 4096 { colourCache = [:] }
        let made = Self.rgb(Int(c & 0xFFFFFF))
        colourCache[c] = made
        return made
    }

    // MARK: - What is on screen

    private var cols = 0, rows = 0, screenCols = 0
    private var shown = UnsafeMutablePointer<TermCell>.allocate(capacity: 1), scratch = UnsafeMutablePointer<TermCell>.allocate(capacity: 1)
    private var topRow = 0, marksOf: TermMarks?
    private var cursor: (row: Int, col: Int, shape: Int)?
    private var followed = true
    private var link: CADisplayLink?
    private var dirty = false, lastEnd = 0, skip = false
    private(set) var framesDrawn = 0

    /// Shows this session. The one before keeps running, unwatched.
    func show(_ s: TermSession?) {
        session?.watch(false); session?.onOutput = {}
        unmark()
        session = s; held = false
        for i in 0..<cols * rows { shown[i].ch = UInt32.max }   // nothing of the one before
        s?.onOutput = { [weak self] in self?.wake() }
        fit()
        s?.watch(canBeSeen)
        redrawAll()
        onScrolled(s?.anchor != nil)
    }

    private var canBeSeen: Bool { window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        link?.invalidate(); link = nil
        guard let window else { return }
        let l = displayLink(target: self, selector: #selector(tick))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        l.isPaused = true
        l.add(to: .main, forMode: .common)
        link = l
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(sight), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] { c.addObserver(self, selector: #selector(keyChanged), name: n, object: window) }
        makeFonts(); fit(); sight()
    }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); makeFonts(); fit(); redrawAll() }
    @objc func sight() {
        session?.watch(canBeSeen)
        if canBeSeen { wake() } else { link?.isPaused = true }
    }
    @objc private func keyChanged() { drawCursorRow() }

    /// Something changed: draw with the display's next picture.
    func wake() { dirty = true; if canBeSeen { link?.isPaused = false } }

    @objc private func tick() {
        guard dirty else { link?.isPaused = true; return }
        // Every row was replaced since the last picture: nobody reads that, so every other picture is enough.
        if skip { skip = false; return }
        dirty = false
        let began = TermWork.now()
        refresh()
        TermWork.add(since: began)
    }

    private func redrawAll() {
        needsDisplay = true   // with the text already there: this may be drawn before the next copy is taken
        wake()
    }

    /// Takes a copy of the rows in view and marks those that differ from what is drawn.
    private func refresh() {
        guard let s = session, rows > 0 else { return }
        s.acknowledge()
        var end = 0, was = cursor
        let limits = s.with { core -> (Int, Int) in
            marksOf = core.marks
            screenCols = core.cols
            let screen = core.screenTop, first = core.firstRow
            end = screen
            if let a = s.anchor { if core.isAlternate || (a >= screen && !held) { s.anchor = nil } else if a < first { s.anchor = first } }
            let top = s.anchor ?? screen
            var wraps = false
            if core.cols == cols { for r in 0..<rows { core.read(row: top + r, into: scratch + r * cols, wraps: &wraps) } }
            else {   // the size is about to follow the window
                scratch.update(repeating: TermCell(), count: cols * rows)
                let line = UnsafeMutablePointer<TermCell>.allocate(capacity: core.cols)
                defer { line.deallocate() }
                for r in 0..<rows { core.read(row: top + r, into: line, wraps: &wraps); (scratch + r * cols).update(from: line, count: min(cols, core.cols)) }
            }
            cursor = core.cursorVisible && s.ended == nil ? (core.screenTop + core.y - top, core.x, core.cursorShape) : nil
            if top != topRow, s.selection != nil || !marked.isEmpty { needsDisplay = true }   // the bands move, also over rows that read the same
            topRow = top
            return (first, screen)
        }
        skip = end - lastEnd >= rows && s.anchor == nil
        lastEnd = end
        for r in 0..<rows where memcmp(shown + r * cols, scratch + r * cols, cols * MemoryLayout<TermCell>.stride) != 0 { mark(row: r) }
        swap(&shown, &scratch)
        if was?.row != cursor?.row || was?.col != cursor?.col || was?.shape != cursor?.shape {
            if let w = was { mark(row: w.row) }
            if let c = cursor { mark(row: c.row) }
            was = nil
            if !composing.isEmpty { inputContext?.invalidateCharacterCoordinates() }
        }
        framesDrawn += 1
        let follows = s.anchor.map { $0 >= end } ?? true
        if followed != follows { followed = follows; onScrolled(!follows) }
        bar(limits.0, limits.1)
    }
    private func mark(row r: Int) { if r >= 0, r < rows { setNeedsDisplay(rect(row: r)) } }
    private func rect(row r: Int) -> NSRect { NSRect(x: 0, y: Self.pad + CGFloat(r) * cell.height, width: bounds.width, height: cell.height) }
    private func drawCursorRow() { if let c = cursor { mark(row: c.row) } }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let began = TermWork.now()
        defer { TermWork.add(since: began) }
        ctx.setFillColor(ground)
        ctx.fill(dirtyRect)
        guard rows > 0, session != nil else { return }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.setShouldSmoothFonts(false)
        for r in 0..<rows {
            let area = rect(row: r)
            if area.intersects(dirtyRect), needsToDraw(area) { drawRow(ctx, r) }
        }
        drawComposing(ctx)
    }

    private var run: [CGGlyph] = [], places: [CGPoint] = []

    private func drawRow(_ ctx: CGContext, _ r: Int) {
        let line = shown + r * cols, y = Self.pad + CGFloat(r) * cell.height, w = cell.width, left = Self.pad
        guard line[0].ch != UInt32.max else { return }
        let picked = session?.selection?.columns(row: topRow + r, cols: cols)
        // Grounds, neighbours of one colour together.
        var i = 0
        while i < cols {
            let c = line[i], inverse = c.flags & TermFlag.inverse != 0
            guard c.bg != 0 || inverse else { i += 1; continue }
            var j = i + 1
            while j < cols, line[j].bg == c.bg, line[j].fg == c.fg, (line[j].flags ^ c.flags) & TermFlag.inverse == 0 { j += 1 }
            ctx.setFillColor(inverse ? paint(c.fg, ink) : paint(c.bg, ground))
            ctx.fill(CGRect(x: left + CGFloat(i) * w, y: y, width: CGFloat(j - i) * w, height: cell.height))
            i = j
        }
        func band(_ c: Range<Int>, _ colour: NSColor, _ alpha: CGFloat) {
            ctx.setFillColor(colour.withAlphaComponent(alpha).cgColor)
            ctx.fill(CGRect(x: left + CGFloat(c.lowerBound) * w, y: y, width: CGFloat(c.count) * w, height: cell.height))
        }
        if !marked.isEmpty {
            var cells = TermFind.Line()
            cells.add(line, cols, topRow + r)
            for m in marked.matches(cells) { if let c = m.columns(row: topRow + r, cols: cols) { band(c, .systemYellow, colours.dark ? 0.3 : 0.4) } }
            if let c = current?.columns(row: topRow + r, cols: cols) { band(c, .systemOrange, 0.6) }
        }
        if let picked { band(picked, colours.accent, colours.dark ? 0.32 : 0.22) }

        let active = window?.isKeyWindow == true && window?.firstResponder === self
        var under: Int?   // the column whose letter is drawn in the ground's colour, on the cursor
        if let c = cursor, c.row == r, c.col < cols, composing.isEmpty {
            let box = CGRect(x: left + CGFloat(c.col) * w, y: y, width: line[c.col].flags & TermFlag.wide != 0 ? w * 2 : w, height: cell.height)
            if !active { ctx.setStrokeColor(colours.quiet.cgColor); ctx.setLineWidth(1); ctx.stroke(box.insetBy(dx: 0.5, dy: 0.5)) } else {
                ctx.setFillColor(ink)
                switch c.shape {
                case 1: ctx.fill(CGRect(x: box.minX, y: box.maxY - 2, width: box.width, height: 2))
                case 2: ctx.fill(CGRect(x: box.minX, y: box.minY, width: 2, height: box.height))
                default: ctx.fill(box); under = c.col
                }
            }
        }

        // Letters, neighbours of one font and colour together. Their places go through the text matrix, which is upside down.
        let base = y + baseline
        i = 0
        while i < cols {
            let c = line[i]
            let lined = c.flags & (TermFlag.underline | TermFlag.strike) != 0
            if (c.ch == 32 && c.marks == 0 && !lined) || c.flags & (TermFlag.tail | TermFlag.hidden | TermFlag.spacer) != 0 { i += 1; continue }
            let style = Int(c.flags & 1) | (c.flags & TermFlag.italic != 0 ? 2 : 0)
            var colour = i == under ? ground : c.flags & TermFlag.inverse != 0 ? paint(c.bg, ground) : paint(c.fg, ink)
            if c.flags & TermFlag.dim != 0, let faint = colour.copy(alpha: 0.6) { colour = faint }
            ctx.setFillColor(colour)
            let x = left + CGFloat(i) * w
            if c.marks != 0 { drawMarks(ctx, c, colour, style, x, base); i += 1; continue }
            guard c.ch < 128 else {
                if let g = glyph(c.ch, style) {
                    var one = g.glyph, at = CGPoint(x: x, y: -base)
                    CTFontDrawGlyphs(fonts[g.font], &one, &at, 1, ctx)
                }
                if lined { lines(ctx, c, x, y, c.flags & TermFlag.wide != 0 ? 2 * w : w) }
                i += 1
                continue
            }
            run.removeAll(keepingCapacity: true); places.removeAll(keepingCapacity: true)
            var j = i
            while j < cols, line[j].ch < 128, line[j].marks == 0, line[j].sameStyle(c), j == i || j != under, line[j].flags & (TermFlag.tail | TermFlag.spacer) == 0 {
                if line[j].ch != 32 { run.append(ascii[style][Int(line[j].ch)]); places.append(CGPoint(x: left + CGFloat(j) * w, y: -base)) }
                j += 1
                if i == under { break }
            }
            if !run.isEmpty { CTFontDrawGlyphs(fonts[style], run, places, run.count, ctx) }
            if lined { lines(ctx, c, x, y, CGFloat(j - i) * w) }
            i = j
        }
    }

    private func lines(_ ctx: CGContext, _ c: TermCell, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat) {
        if c.flags & TermFlag.underline != 0 { ctx.fill(CGRect(x: x, y: y + baseline + 2, width: width, height: 1)) }
        if c.flags & TermFlag.strike != 0 { ctx.fill(CGRect(x: x, y: y + (baseline * 0.68).rounded(), width: width, height: 1)) }
    }
    /// A letter with marks that have no character of their own together.
    private func drawMarks(_ ctx: CGContext, _ c: TermCell, _ colour: CGColor, _ style: Int, _ x: CGFloat, _ y: CGFloat) {
        var s = String.UnicodeScalarView()
        for v in [c.ch] + (marksOf?.list(c.marks) ?? []) { if let u = Unicode.Scalar(v) { s.append(u) } }
        words(ctx, String(s), fonts[style], colour, x, y)
    }
    private func words(_ ctx: CGContext, _ s: String, _ font: CTFont, _ colour: CGColor, _ x: CGFloat, _ y: CGFloat) {
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour]))
        ctx.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(l, ctx)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    }

    private func drawComposing(_ ctx: CGContext) {
        guard !composing.isEmpty, let c = cursor, c.row >= 0, c.row < rows else { return }
        let x = Self.pad + CGFloat(c.col) * cell.width, y = Self.pad + CGFloat(c.row) * cell.height
        let width = CGFloat(composing.unicodeScalars.reduce(0) { $0 + TermWidth.of($1.value) }) * cell.width
        ctx.setFillColor(ground); ctx.fill(CGRect(x: x, y: y, width: width + 2, height: cell.height))
        words(ctx, composing, fonts[0], ink, x, y + baseline)
        ctx.setFillColor(ink)
        ctx.fill(CGRect(x: x, y: y + cell.height - 2, width: width, height: 1))
        ctx.fill(CGRect(x: x + width, y: y, width: 2, height: cell.height))
    }

    // MARK: - Size

    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); fit(); redrawAll() }

    private var sizing: DispatchWorkItem?
    /// While an edge beside it is dragged the text stands as it is; the rows and columns follow when this is let go.
    var holds = false { didSet { if !holds, oldValue { fit(); redrawAll() } } }
    /// Rows and columns that fit. The program is told a moment after the last change, not at every step of a drag.
    private func fit() {
        let c = min(max(Int((bounds.width - Self.pad * 2) / cell.width), 2), TermCore.colsRange.upperBound)
        let r = min(max(Int((bounds.height - Self.pad * 1.5) / cell.height), 1), TermCore.rowsRange.upperBound)
        guard !holds, bounds.width > 40, bounds.height > 20 else { return }
        if c != cols || r != rows {
            shown.deallocate(); scratch.deallocate()
            cols = c; rows = r
            shown = .allocate(capacity: c * r); shown.initialize(repeating: TermCell(ch: UInt32.max), count: c * r)
            scratch = .allocate(capacity: c * r); scratch.initialize(repeating: TermCell(), count: c * r)
            onSizeChange()
        }
        sizing?.cancel()
        guard let s = session else { return }
        let apply = DispatchWorkItem { [weak self, weak s] in
            guard let self, let s, self.session === s else { return }
            s.resize(cols: self.cols, rows: self.rows)
            self.redrawAll()
        }
        if inLiveResize { sizing = apply; DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: apply) } else { apply.perform() }
    }
    var gridSize: (cols: Int, rows: Int) { (cols, rows) }
    /// How far down from the top there is something on the screen, or the cursor.
    var foot: CGFloat {
        guard let s = session else { return 0 }
        let last = s.with { c -> Int in
            let row = UnsafeMutablePointer<TermCell>.allocate(capacity: c.cols); defer { row.deallocate() }
            var wraps = false, r = c.rows - 1
            while r > c.y { if c.read(row: c.screenTop + r, into: row, wraps: &wraps), (0..<c.cols).contains(where: { row[$0].ch != 32 && row[$0].ch != 0 }) { break }; r -= 1 }
            return r
        }
        return Self.pad + CGFloat(last + 1) * cell.height
    }

    // MARK: - Scrolling back

    private let thumb = CALayer()
    private var thumbDrag: CGFloat?, wheel: CGFloat = 0, limits = (0, 0)

    /// The thin bar on the right, only while scrolled back.
    private func bar(_ first: Int, _ screen: Int) {
        limits = (first, screen)
        if thumb.superlayer == nil { thumb.cornerRadius = 3; layer?.addSublayer(thumb) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let a = session?.anchor, a < screen, screen > first else { thumb.isHidden = true; return }
        thumb.isHidden = false
        thumb.backgroundColor = colours.quiet.withAlphaComponent(0.7).cgColor
        thumb.frame = thumbRect(a)
    }
    private func thumbRect(_ a: Int) -> NSRect {
        let all = CGFloat(limits.1 - limits.0 + rows), room = bounds.height - 8
        let h = max(28, room * CGFloat(rows) / all)
        return NSRect(x: bounds.width - 9, y: 4 + (room - h) * CGFloat(a - limits.0) / CGFloat(max(1, limits.1 - limits.0)), width: 6, height: h)
    }

    /// Moves the view by rows; up is negative. At the end it follows the output again.
    func scroll(by n: Int) {
        guard let s = session, n != 0 else { return }
        let (first, screen) = s.with { ($0.firstRow, $0.screenTop) }
        let to = max(first, (s.anchor ?? screen) + n)
        held = dragTimer != nil   // picking on past the edge: it stays at the end rather than following
        s.anchor = to < screen ? to : held ? screen : nil
        wake()
    }
    func scrollToEnd() { session?.anchor = nil; held = false; wake() }
    /// Brings a row into view, a third from the top.
    func reveal(row: Int) {
        guard let s = session else { return }
        let (first, screen) = s.with { ($0.firstRow, $0.screenTop) }
        let top = s.anchor ?? screen
        guard row < top || row >= top + rows else { return }
        let to = max(first, row - rows / 3)
        s.anchor = to >= screen ? nil : to
        wake()
    }

    override func scrollWheel(with e: NSEvent) {
        guard let s = session else { return }
        wheel += e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / cell.height : e.scrollingDeltaY * 3
        let n = Int(wheel)
        guard n != 0 else { return }
        wheel -= CGFloat(n)
        let (full, app) = s.with { ($0.isAlternate, $0.cursorKeys) }
        // Full-screen programs have no lines above: the wheel moves in them like the arrow keys.
        if full { s.send(String(repeating: (app ? "\u{1b}O" : "\u{1b}[") + (n > 0 ? "A" : "B"), count: min(abs(n), rows))) } else { scroll(by: -n) }
    }

    // MARK: - Mouse

    private var anchorSpan: TermSelection?, unit = 1, dragTimer: Timer?
    /// The view stands still while text is being picked, however much comes in below.
    private var held = false
    private func hold() {
        guard let s = session, s.selection != nil, s.anchor == nil, !s.with({ $0.isAlternate }) else { return }
        s.anchor = topRow; held = true
    }
    /// Picked and copied, or not wanted: it follows the output again, unless that has gone on meanwhile (then the arrow leads there).
    private func letGo() {
        guard held, let s = session else { return }
        held = false
        if let a = s.anchor, a >= s.with({ $0.screenTop }) { s.anchor = nil }
        wake()
    }

    private func spot(_ e: NSEvent) -> TermSpot {
        let p = convert(e.locationInWindow, from: nil)
        let r = min(max(Int((p.y - Self.pad) / cell.height), 0), rows - 1)
        return TermSpot(row: topRow + r, col: min(max(Int(((p.x - Self.pad) / cell.width + (unit == 1 ? 0.5 : 0)).rounded(.down)), 0), cols))
    }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        guard let s = session, rows > 0 else { return }
        let p = convert(e.locationInWindow, from: nil)
        if let a = s.anchor, p.x > bounds.width - 14 {
            let t = thumbRect(a)
            thumbDrag = t.insetBy(dx: -5, dy: 0).contains(p) ? p.y - t.minY : t.height / 2
            dragThumb(p.y)
            return
        }
        unit = min(3, e.clickCount)
        let at = spot(e)
        if e.modifierFlags.contains(.shift), let old = s.selection { anchorSpan = TermSelection(from: old.from, to: old.from); extend(to: at); return }
        let span = whole(at)
        anchorSpan = span
        s.selection = unit == 1 ? nil : span
        hold()
        redrawAll()
    }
    override func mouseDragged(with e: NSEvent) {
        if thumbDrag != nil { dragThumb(convert(e.locationInWindow, from: nil).y); return }
        guard anchorSpan != nil else { return }
        extend(to: spot(e))
        // Past the edge the text moves on by itself.
        let y = convert(e.locationInWindow, from: nil).y, by = y < 0 ? -1 : y > bounds.height ? 1 : 0
        dragTimer?.invalidate(); dragTimer = nil
        if by != 0 {
            dragTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.scroll(by: by * 2)
                    let r = (self.session?.anchor ?? self.limits.1) + (by < 0 ? 0 : self.rows - 1)
                    self.extend(to: TermSpot(row: r, col: by < 0 ? 0 : self.cols))
                }
            }
        }
    }
    override func mouseUp(with e: NSEvent) { thumbDrag = nil; dragTimer?.invalidate(); dragTimer = nil; if session?.selection == nil { letGo() } }

    private func dragThumb(_ y: CGFloat) {
        guard let s = session, let a = s.anchor, let grip = thumbDrag else { return }
        let h = thumbRect(a).height, part = (y - grip - 4) / max(1, bounds.height - 8 - h)
        let to = limits.0 + Int((min(max(part, 0), 1) * CGFloat(limits.1 - limits.0)).rounded())
        s.anchor = min(to, limits.1 - 1)   // stays scrolled back until let go of, or the bar would vanish under the pointer
        wake()
    }

    private func extend(to at: TermSpot) {
        guard let s = session, let a = anchorSpan else { return }
        let b = whole(at), (a0, a1) = a.ordered, (b0, b1) = b.ordered
        s.selection = b0 < a0 ? TermSelection(from: a1, to: b0) : TermSelection(from: a0, to: max(a1, b1))
        hold()
        redrawAll()
    }

    /// The spot itself, the word around it, or the whole line, by the number of clicks.
    private func whole(_ at: TermSpot) -> TermSelection {
        guard unit > 1, let s = session else { return TermSelection(from: at, to: at) }
        return s.with { core in
            let row = UnsafeMutablePointer<TermCell>.allocate(capacity: core.cols)
            defer { row.deallocate() }
            var wraps = false
            if unit == 3 {
                var a = at.row, b = at.row
                while a > core.firstRow, core.read(row: a - 1, into: row, wraps: &wraps), wraps { a -= 1 }
                while core.read(row: b, into: row, wraps: &wraps), wraps { b += 1 }
                return TermSelection(from: TermSpot(row: a, col: 0), to: TermSpot(row: b, col: core.cols))
            }
            guard core.read(row: at.row, into: row, wraps: &wraps) else { return TermSelection(from: at, to: at) }
            func part(_ i: Int) -> Bool {
                guard row[i].flags & TermFlag.tail == 0 else { return true }
                guard let u = Unicode.Scalar(row[i].ch) else { return false }
                return u.properties.isAlphabetic || u.properties.numericType != nil || "_-./~:@%+=&?#".unicodeScalars.contains(u)
            }
            let c = min(at.col, core.cols - 1)
            guard part(c) else { return TermSelection(from: TermSpot(row: at.row, col: c), to: TermSpot(row: at.row, col: c + 1)) }
            var a = c, b = c + 1
            while a > 0, part(a - 1) { a -= 1 }
            while b < core.cols, part(b) { b += 1 }
            return TermSelection(from: TermSpot(row: at.row, col: a), to: TermSpot(row: at.row, col: b))
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        for (title, icon, action) in [(L("Copy", "Sao chép"), "doc.on.doc", #selector(copy(_:))), (L("Paste", "Dán"), "doc.on.clipboard", #selector(paste(_:))),
                                      (L("Select all", "Chọn tất cả"), "selection.pin.in.out", #selector(selectAll(_:)))] {
            let i = m.addItem(withTitle: title, action: action, keyEquivalent: "")
            i.target = self; i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
        }
        return m
    }

    // MARK: - Clipboard

    @objc func copy(_ sender: Any?) {
        guard let s = session, let picked = s.selection else { return }
        let text = s.text(picked)
        guard !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        letGo()
    }
    @objc func paste(_ sender: Any?) {
        if let text = NSPasteboard.general.string(forType: .string) { paste(words: text) }
    }
    func paste(words text: String) {
        unmark()
        scrollToEnd()
        session?.paste(text)
        for o in others() { o.anchor = nil; o.paste(text) }
    }
    @objc override func selectAll(_ sender: Any?) {
        guard let s = session else { return }
        s.selection = s.with { TermSelection(from: TermSpot(row: $0.firstRow, col: 0), to: TermSpot(row: $0.screenTop + $0.rows - 1, col: $0.cols)) }
        redrawAll()
    }

    /// A file dropped on the terminal types its path.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { session?.pty == nil ? [] : .copy }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let files = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty else { return false }
        paste(words: files.map { LogCommand.quote($0.path) }.joined(separator: " ") + " ")
        return true
    }

    // MARK: - Keys

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard window?.firstResponder === self, e.type == .keyDown else { return false }
        guard e.modifierFlags.intersection([.command, .control, .option]) == .command else { return false }
        switch e.charactersIgnoringModifiers {
        case "c": copy(nil); return true
        case "v": paste(nil); return true
        case "a": selectAll(nil); return true
        default: return false
        }
    }

    override func keyDown(with e: NSEvent) {
        guard let s = session else { return }
        NSCursor.setHiddenUntilMouseMoves(true)
        if composing.isEmpty, let bytes = special(e) {
            recent = ""
            if s.pty != nil { toEnd(); s.send(bytes) }
            // Arrow keys are said differently to a program that asked for it, so each screen gets its own.
            if !bytes.isEmpty { for o in others() { o.anchor = nil; if let b = special(e, for: o) { o.send(b) } } }
            return
        }
        // A held key repeats, rather than offering accents.
        if e.isARepeat, composing.isEmpty, let c = e.characters, !c.isEmpty, e.modifierFlags.intersection([.command, .control]).isEmpty { typed(c); return }
        inputContext?.handleEvent(e)
    }

    private func toEnd() { if session?.anchor != nil { scrollToEnd() }; if session?.selection != nil { session?.selection = nil; redrawAll() } }
    private func typed(_ s: String) {
        guard session?.pty != nil || !others().isEmpty else { return }
        toEnd()
        session?.send(s)
        for o in others() { o.anchor = nil; o.send(s) }
        recent = String((recent + s).suffix(64))
    }

    /// Keys that are not text. nil leaves the event to the input method.
    private func special(_ e: NSEvent, for other: TermSession? = nil) -> String? {
        let m = e.modifierFlags.intersection([.shift, .control, .option, .command])
        if m.contains(.command) { return nil }
        let app = (other ?? session)?.with { $0.cursorKeys } ?? false
        let shift = m.contains(.shift), option = m.contains(.option), control = m.contains(.control)
        let code = 1 + (shift ? 1 : 0) + (option ? 2 : 0) + (control ? 4 : 0)
        func arrow(_ c: String) -> String { code == 1 ? (app ? "\u{1b}O" : "\u{1b}[") + c : "\u{1b}[1;\(code)\(c)" }
        func tilde(_ n: Int) -> String { code == 1 ? "\u{1b}[\(n)~" : "\u{1b}[\(n);\(code)~" }
        switch Int(e.keyCode) {
        case 36, 76: return option ? "\u{1b}\r" : "\r"
        case 48: return shift ? "\u{1b}[Z" : "\t"
        case 51: return option ? "\u{1b}\u{7f}" : "\u{7f}"
        case 53: return "\u{1b}"
        case 117: return tilde(3)
        case 126: return arrow("A")
        case 125: return arrow("B")
        case 124: return m == .option ? "\u{1b}f" : arrow("C")   // a word on, as in Terminal
        case 123: return m == .option ? "\u{1b}b" : arrow("D")
        case 115: return arrow("H")
        case 119: return arrow("F")
        case 116: if shift { scroll(by: -(rows - 1)); return "" }; return tilde(5)
        case 121: if shift { scroll(by: rows - 1); return "" }; return tilde(6)
        case 122: return code == 1 ? "\u{1b}OP" : "\u{1b}[1;\(code)P"
        case 120: return code == 1 ? "\u{1b}OQ" : "\u{1b}[1;\(code)Q"
        case 99: return code == 1 ? "\u{1b}OR" : "\u{1b}[1;\(code)R"
        case 118: return code == 1 ? "\u{1b}OS" : "\u{1b}[1;\(code)S"
        case 96: return tilde(15)
        case 97: return tilde(17)
        case 98: return tilde(18)
        case 100: return tilde(19)
        case 101: return tilde(20)
        case 109: return tilde(21)
        case 103: return tilde(23)
        case 111: return tilde(24)
        default: break
        }
        guard control, let c = e.charactersIgnoringModifiers?.lowercased().unicodeScalars.first else { return nil }
        let byte: UInt8
        switch c {
        case "a"..."z": byte = UInt8(c.value - 96)
        case " ", "2", "@": byte = 0
        case "[", "3": byte = 27
        case "\\", "4": byte = 28
        case "]", "5": byte = 29
        case "^", "6": byte = 30
        case "-", "_", "/", "7": byte = 31
        default: return ""
        }
        return (option ? "\u{1b}" : "") + String(UnicodeScalar(byte))
    }

    // MARK: - Input methods (Vietnamese Telex, VNI and others)

    /// Letters still being put together. They are shown at the cursor and sent when they are done.
    private var composing = ""
    /// What was typed since the last key that is not text: an input method may want to change the end of it.
    private var recent = ""

    private func unmark() { composing = ""; recent = ""; inputContext?.discardMarkedText() }

    func insertText(_ string: Any, replacementRange: NSRange) {
        let s = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        let had = !composing.isEmpty
        composing = ""
        if had { drawCursorRow() }
        // Letters already sent are taken back with Backspace, then typed again as they should be.
        let sent = recent as NSString
        if replacementRange.location != NSNotFound, replacementRange.length > 0, NSMaxRange(replacementRange) == sent.length {
            let n = sent.substring(with: replacementRange).count
            session?.send([UInt8](repeating: 0x7F, count: n))
            for o in others() { o.send([UInt8](repeating: 0x7F, count: n)) }
            recent = sent.substring(to: replacementRange.location)
        }
        if !s.isEmpty { typed(s) }
    }
    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        composing = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        if !composing.isEmpty { toEnd() }
        needsDisplay = true
    }
    func unmarkText() { let s = composing; composing = ""; needsDisplay = true; if !s.isEmpty { typed(s) } }
    func hasMarkedText() -> Bool { !composing.isEmpty }
    func markedRange() -> NSRange { composing.isEmpty ? NSRange(location: NSNotFound, length: 0) : NSRange(location: (recent as NSString).length, length: (composing as NSString).length) }
    func selectedRange() -> NSRange { NSRange(location: (recent as NSString).length + (composing as NSString).length, length: 0) }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        let all = (recent + composing) as NSString
        guard range.location != NSNotFound, range.location < all.length else { return nil }
        let r = NSRange(location: range.location, length: min(range.length, all.length - range.location))
        actualRange?.pointee = r
        return NSAttributedString(string: all.substring(with: r))
    }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let c = cursor ?? (0, 0, 0)
        let r = NSRect(x: Self.pad + CGFloat(c.col) * cell.width, y: Self.pad + CGFloat(c.row) * cell.height, width: cell.width, height: cell.height)
        return window?.convertToScreen(convert(r, to: nil)) ?? r
    }
    override func doCommand(by selector: Selector) {}   // the keys were dealt with in `special`

    override func becomeFirstResponder() -> Bool { drawCursorRow(); onFocus(); return true }
    override func resignFirstResponder() -> Bool { unmarkText(); drawCursorRow(); return true }

    // MARK: - VoiceOver

    override func accessibilityValue() -> Any? {
        guard let s = session, rows > 0 else { return "" }
        return s.text(TermSelection(from: TermSpot(row: topRow, col: 0), to: TermSpot(row: topRow + rows - 1, col: cols)))
    }
    override func accessibilitySelectedText() -> String? { session.flatMap { s in s.selection.map { s.text($0) } } }
}
