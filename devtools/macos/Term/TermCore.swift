import Foundation

// The terminal itself, without a process or a window: bytes go in, a grid of cells and the lines above it come out.
//
// What a server sends is not trusted. Every number and buffer has a limit, unknown sequences are skipped, and nothing it
// sends can write the clipboard (OSC 52), open a link (OSC 8), run anything, or be echoed back as if typed (title reports).

/// One screen of cells. Rows are reached through `map`, so scrolling moves a few numbers and no text.
final class TermGrid {
    let cols: Int, rows: Int
    private let cells: UnsafeMutablePointer<TermCell>
    private let map: UnsafeMutablePointer<Int32>
    /// Per row of memory: columns that may hold something, and whether the text goes on in the next row.
    private let filled: UnsafeMutablePointer<Int32>
    private let wrap: UnsafeMutablePointer<Bool>
    /// A wide character was drawn since the last full clear: only then do halves need care.
    var hasWide = false

    init(cols: Int, rows: Int) {
        self.cols = cols; self.rows = rows
        cells = .allocate(capacity: cols * rows); cells.initialize(repeating: TermCell(), count: cols * rows)
        map = .allocate(capacity: rows); for i in 0..<rows { map[i] = Int32(i) }
        filled = .allocate(capacity: rows); filled.initialize(repeating: 0, count: rows)
        wrap = .allocate(capacity: rows); wrap.initialize(repeating: false, count: rows)
    }
    deinit { cells.deallocate(); map.deallocate(); filled.deallocate(); wrap.deallocate() }

    @inline(__always) func row(_ y: Int) -> UnsafeMutablePointer<TermCell> { cells + Int(map[y]) * cols }
    @inline(__always) func used(_ y: Int) -> Int { Int(filled[Int(map[y])]) }
    @inline(__always) func touch(_ y: Int, upTo x: Int) { let p = Int(map[y]); if filled[p] < Int32(x) { filled[p] = Int32(x) } }
    @inline(__always) func wraps(_ y: Int) -> Bool { wrap[Int(map[y])] }
    @inline(__always) func setWraps(_ y: Int, _ on: Bool) { wrap[Int(map[y])] = on }

    /// Blanks columns `a ..< b`, in the background colour in use as programs expect.
    func erase(_ y: Int, _ a: Int, _ b: Int, _ bg: UInt32) {
        guard a < b else { return }
        let r = row(y), p = Int(map[y])
        if hasWide {
            if a > 0, r[a].flags & TermFlag.tail != 0 { r[a - 1].ch = 32; r[a - 1].flags &= TermFlag.style }
            if b < cols, r[b].flags & TermFlag.tail != 0 { r[b].flags &= TermFlag.style }
        }
        if b == cols { wrap[p] = false }
        if bg == 0 {
            let end = min(b, Int(filled[p]))
            if a < end { (r + a).update(repeating: TermCell(), count: end - a) }
            if b >= Int(filled[p]) { filled[p] = min(filled[p], Int32(a)) }
        } else {
            (r + a).update(repeating: TermCell(bg: bg), count: b - a)
            filled[p] = max(filled[p], Int32(b))
        }
    }

    /// Rows `top ... bottom` move up by one; a blank one comes in below.
    @inline(__always) func scrollUp(_ top: Int, _ bottom: Int, _ bg: UInt32) {
        let first = map[top]
        if bottom > top { (map + top).update(from: map + top + 1, count: bottom - top) }
        map[bottom] = first
        erase(bottom, 0, cols, bg)
    }
    func scrollDown(_ top: Int, _ bottom: Int, _ bg: UInt32) {
        let last = map[bottom]
        if bottom > top { memmove(map + top + 1, map + top, (bottom - top) * MemoryLayout<Int32>.stride) }
        map[top] = last
        erase(top, 0, cols, bg)
    }
    func clear(_ bg: UInt32) { for y in 0..<rows { erase(y, 0, cols, bg) }; if bg == 0 { hasWide = false } }
}

final class TermCore {
    static let colsRange = 2...1000, rowsRange = 1...500

    private(set) var cols: Int, rows: Int
    let marks = TermMarks()
    let history: TermHistory
    private var main: TermGrid, alt: TermGrid?
    private(set) var grid: TermGrid

    private struct Saved { var x = 0, y = 0; var pen = TermCell(); var pending = false, origin = false; var g0 = false, g1 = false, shifted = false }

    // Where the next character goes, and how it looks.
    private(set) var x = 0, y = 0
    /// The last column was written: the next character starts a new row first.
    private(set) var pending = false
    private var pen = TermCell()
    private var top = 0, bottom: Int
    private var saved = Saved(), savedAlt = Saved()
    private var tabs: [Bool]
    /// Line-drawing letters (DEC special graphics) in either of the two sets, and which set is in use.
    private var g0 = false, g1 = false, shifted = false
    private var lastPrinted: UInt32 = 0

    private var autowrap = true, origin = false, insertMode = false, newlineMode = false
    private(set) var cursorVisible = true, cursorKeys = false, keypadKeys = false, bracketedPaste = false
    /// 0 block, 1 underline, 2 bar.
    private(set) var cursorShape = 0
    var isAlternate: Bool { alt != nil }
    /// Lines written since the start; a full-screen program's do not count.
    private(set) var linesCome = 0

    /// Window title a program asked for: one line, no control characters, at most 200 of them.
    private(set) var title = ""
    /// Goes up with every piece of output, so a window knows whether there is anything new.
    private(set) var version: UInt64 = 0
    /// Answers to the few questions a program may ask (where is the cursor, what are you). Fixed words only.
    var reply: (String) -> Void = { _ in }
    /// Which commands are run, for the history.
    let watch = TermWatch()

    init(cols: Int, rows: Int, limit: Int = 10_000, bytesLimit: Int = 32 << 20) {
        self.cols = min(max(cols, Self.colsRange.lowerBound), Self.colsRange.upperBound)
        self.rows = min(max(rows, Self.rowsRange.lowerBound), Self.rowsRange.upperBound)
        bottom = self.rows - 1
        main = TermGrid(cols: self.cols, rows: self.rows)
        grid = main
        history = TermHistory(cols: self.cols, marks: marks, limit: limit, bytesLimit: bytesLimit)
        tabs = (0..<self.cols).map { $0 % 8 == 0 }
    }

    /// Number of the screen's first row, counted from the start of the session.
    var screenTop: Int { history.endRow }
    /// Oldest row that can be shown. A full-screen program has nothing above it.
    var firstRow: Int { isAlternate ? screenTop : history.firstRow }

    /// Copies one row, `cols` cells, from the lines above or from the screen.
    @discardableResult
    func read(row: Int, into out: UnsafeMutablePointer<TermCell>, wraps: inout Bool) -> Bool {
        let at = row - screenTop
        if at < 0 { return history.read(row: row, into: out, wraps: &wraps) }
        guard at < rows else { out.update(repeating: TermCell(), count: cols); wraps = false; return false }
        out.update(from: grid.row(at), count: cols)
        wraps = grid.wraps(at)
        return true
    }

    // MARK: - Bytes in

    private enum State { case ground, escape, escapeMid, csi, csiSkip, osc, oscEnd, text, textEnd }
    private var state = State.ground
    private var utfNeed = 0, utfValue: UInt32 = 0, utfLow: UInt8 = 0x80, utfHigh: UInt8 = 0xBF
    // A sequence's numbers: at most 32, none above 65535. A bit in `joined` marks one that came after a colon.
    private static let mostParams = 32
    private let params = UnsafeMutablePointer<Int32>.allocate(capacity: 32)
    private var paramCount = 0, joined: UInt32 = 0
    private var prefix: UInt8 = 0, middle: UInt8 = 0
    private static let mostOsc = 1024
    private var osc: [UInt8] = []
    private var oscTooLong = false

    deinit { params.deallocate() }

    func feed(_ data: [UInt8]) { data.withUnsafeBufferPointer { if let p = $0.baseAddress { feed(p, $0.count) } } }

    func feed(_ p: UnsafePointer<UInt8>, _ n: Int) {
        guard n > 0 else { return }
        version &+= 1
        var i = 0
        while i < n {
            let b = p[i]
            switch state {
            case .ground:
                if b &- 0x20 < 0x5F, utfNeed == 0 {
                    var j = i + 1
                    while j < n, p[j] &- 0x20 < 0x5F { j += 1 }
                    putAscii(p + i, j - i)
                    i = j
                    continue
                }
                ground(b)
            case .escape: escape(b)
            case .escapeMid:
                if b < 0x20 { control(b) }
                else if b < 0x30 { middle = 1 }   // two in between: nothing known has that
                else { if b < 0x7F { escapeEnd(b) }; if b != 0x7F { state = .ground } }
            case .csi: csi(b)
            case .csiSkip: if b < 0x20 { control(b) } else if b >= 0x40 && b <= 0x7E { state = .ground }
            case .osc:
                switch b {
                case 0x07: oscDone(); state = .ground
                case 0x1B: state = .oscEnd
                case 0x18, 0x1A: state = .ground
                default: if osc.count < Self.mostOsc { osc.append(b) } else { oscTooLong = true }
                }
            case .oscEnd:
                if b == 0x5C { oscDone(); state = .ground } else { state = .escape; startEscape(); continue }
            case .text:   // DCS, APC, PM, SOS: read past
                if b == 0x1B { state = .textEnd } else if b == 0x18 || b == 0x1A { state = .ground }
            case .textEnd:
                if b == 0x5C { state = .ground } else { state = .escape; startEscape(); continue }
            }
            i += 1
        }
    }

    private func ground(_ b: UInt8) {
        if utfNeed > 0 {
            if b >= utfLow && b <= utfHigh {
                utfValue = utfValue << 6 | UInt32(b & 63)
                utfLow = 0x80; utfHigh = 0xBF
                utfNeed -= 1
                if utfNeed == 0 { put(utfValue) }
                return
            }
            utfNeed = 0
            put(0xFFFD)
        }
        switch b {
        case 0..<0x20: control(b)
        case 0x20..<0x7F: put(UInt32(b))
        case 0xC2...0xDF: utfNeed = 1; utfValue = UInt32(b & 31); utfLow = 0x80; utfHigh = 0xBF
        case 0xE0...0xEF: utfNeed = 2; utfValue = UInt32(b & 15); utfLow = b == 0xE0 ? 0xA0 : 0x80; utfHigh = b == 0xED ? 0x9F : 0xBF
        case 0xF0...0xF4: utfNeed = 3; utfValue = UInt32(b & 7); utfLow = b == 0xF0 ? 0x90 : 0x80; utfHigh = b == 0xF4 ? 0x8F : 0xBF
        case 0x7F: break
        default: put(0xFFFD)
        }
    }

    private func control(_ b: UInt8) {
        switch b {
        case 0x08: if x > 0 { x -= 1 }; pending = false
        case 0x09: tab(1)
        case 0x0A, 0x0B, 0x0C:
            if watch.waits { watch.finished(self) }
            if alt == nil { linesCome += 1 }
            if newlineMode { x = 0 }; lineFeed()
        case 0x0D: x = 0; pending = false
        case 0x0E: shifted = true
        case 0x0F: shifted = false
        case 0x18, 0x1A: state = .ground
        case 0x1B: state = .escape; startEscape()
        default: break
        }
    }

    private func startEscape() { middle = 0; utfNeed = 0 }

    private func escape(_ b: UInt8) {
        state = .ground
        switch b {
        case 0..<0x20: state = .escape; control(b)
        case 0x20..<0x30: middle = b; state = .escapeMid
        case UInt8(ascii: "["): state = .csi; paramCount = 0; joined = 0; prefix = 0; middle = 0; params[0] = -1
        case UInt8(ascii: "]"): state = .osc; osc.removeAll(keepingCapacity: true); oscTooLong = false
        case UInt8(ascii: "P"), UInt8(ascii: "X"), UInt8(ascii: "^"), UInt8(ascii: "_"): state = .text
        case UInt8(ascii: "7"): save()
        case UInt8(ascii: "8"): restore()
        case UInt8(ascii: "D"): lineFeed()
        case UInt8(ascii: "E"): x = 0; lineFeed()
        case UInt8(ascii: "M"): pending = false; if y == top { grid.scrollDown(top, bottom, pen.bg) } else if y > 0 { y -= 1 }
        case UInt8(ascii: "H"): tabs[x] = true
        case UInt8(ascii: "c"): reset()
        case UInt8(ascii: "="): keypadKeys = true
        case UInt8(ascii: ">"): keypadKeys = false
        case 0x7F: state = .escape
        default: break
        }
    }

    private func escapeEnd(_ b: UInt8) {
        switch middle {
        case UInt8(ascii: "("): g0 = b == UInt8(ascii: "0")
        case UInt8(ascii: ")"): g1 = b == UInt8(ascii: "0")
        case UInt8(ascii: "#"):
            guard b == UInt8(ascii: "8") else { return }   // the alignment test: a screen full of E
            for r in 0..<rows { for c in 0..<cols { grid.row(r)[c] = TermCell(ch: 69) }; grid.touch(r, upTo: cols); grid.setWraps(r, false) }
            top = 0; bottom = rows - 1; x = 0; y = 0; pending = false
        default: break
        }
    }

    private func csi(_ b: UInt8) {
        switch b {
        case 0..<0x20: control(b)
        case 0x30...0x39:
            if middle != 0 { state = .csiSkip; return }
            if paramCount == 0 { paramCount = 1 }
            let v = max(0, params[paramCount - 1])
            params[paramCount - 1] = min(65535, v * 10 + Int32(b - 0x30))
        case 0x3A, 0x3B:
            if paramCount == 0 { paramCount = 1 }
            guard paramCount < Self.mostParams, middle == 0 else { state = .csiSkip; return }
            params[paramCount] = -1
            if b == 0x3A { joined |= 1 << UInt32(paramCount) }
            paramCount += 1
        case 0x3C...0x3F: if paramCount == 0, prefix == 0 { prefix = b } else { state = .csiSkip }
        case 0x20..<0x30: middle = middle == 0 ? b : 1
        case 0x40...0x7E: state = .ground; run(b)
        default: if b != 0x7F { state = .csiSkip }
        }
    }

    /// A number of the sequence, at least `least`; `standard` when it was left out.
    @inline(__always) private func number(_ i: Int, _ standard: Int = 1, least: Int = 1) -> Int {
        i < paramCount && params[i] >= 0 ? max(least, Int(params[i])) : standard
    }

    private func run(_ b: UInt8) {
        if middle != 0 {
            if middle == 0x20, b == UInt8(ascii: "q"), prefix == 0 {   // cursor shape
                let n = number(0, 0, least: 0); cursorShape = n >= 5 ? 2 : n >= 3 ? 1 : 0
            } else if middle == UInt8(ascii: "!"), b == UInt8(ascii: "p") { softReset() }
            return
        }
        if prefix != 0 {
            if prefix == UInt8(ascii: "?") {
                switch b {
                case UInt8(ascii: "h"): for i in 0..<paramCount { mode(Int(params[i]), true) }
                case UInt8(ascii: "l"): for i in 0..<paramCount { mode(Int(params[i]), false) }
                case UInt8(ascii: "J"): eraseDisplay(number(0, 0, least: 0))
                case UInt8(ascii: "K"): eraseLine(number(0, 0, least: 0))
                default: break
                }
            } else if prefix == UInt8(ascii: ">"), b == UInt8(ascii: "c") { reply("\u{1b}[>0;0;0c") }
            return
        }
        switch b {
        case UInt8(ascii: "m"): style()
        case UInt8(ascii: "A"): pending = false; y = max(y >= top ? top : 0, y - number(0))
        case UInt8(ascii: "B"), UInt8(ascii: "e"): pending = false; y = min(y <= bottom ? bottom : rows - 1, y + number(0))
        case UInt8(ascii: "C"), UInt8(ascii: "a"): pending = false; x = min(cols - 1, x + number(0))
        case UInt8(ascii: "D"): pending = false; x = max(0, x - number(0))
        case UInt8(ascii: "E"): pending = false; x = 0; y = min(y <= bottom ? bottom : rows - 1, y + number(0))
        case UInt8(ascii: "F"): pending = false; x = 0; y = max(y >= top ? top : 0, y - number(0))
        case UInt8(ascii: "G"), UInt8(ascii: "`"): pending = false; x = min(cols, number(0)) - 1
        case UInt8(ascii: "d"): move(number(0) - 1, x)
        case UInt8(ascii: "H"), UInt8(ascii: "f"): move(number(0) - 1, number(1) - 1)
        case UInt8(ascii: "I"): tab(min(cols, number(0)))
        case UInt8(ascii: "Z"): tab(-min(cols, number(0)))
        case UInt8(ascii: "J"): eraseDisplay(number(0, 0, least: 0))
        case UInt8(ascii: "K"): eraseLine(number(0, 0, least: 0))
        case UInt8(ascii: "X"): pending = false; grid.erase(y, x, min(cols, x + number(0)), pen.bg)
        case UInt8(ascii: "@"): pending = false; shift(right: min(cols - x, number(0)))
        case UInt8(ascii: "P"): pending = false; shift(left: min(cols - x, number(0)))
        case UInt8(ascii: "L"): if y >= top, y <= bottom { for _ in 0..<min(bottom - y + 1, number(0)) { grid.scrollDown(y, bottom, pen.bg) }; x = 0; pending = false }
        case UInt8(ascii: "M"): if y >= top, y <= bottom { for _ in 0..<min(bottom - y + 1, number(0)) { grid.scrollUp(y, bottom, pen.bg) }; x = 0; pending = false }
        case UInt8(ascii: "S"): for _ in 0..<min(bottom - top + 1, number(0)) { scrollUp() }
        case UInt8(ascii: "T"): if paramCount <= 1 { for _ in 0..<min(bottom - top + 1, number(0)) { grid.scrollDown(top, bottom, pen.bg) } }
        case UInt8(ascii: "b"): if lastPrinted != 0 { for _ in 0..<min(cols * rows, number(0)) { put(lastPrinted) } }
        case UInt8(ascii: "g"):
            switch number(0, 0, least: 0) { case 0: tabs[x] = false; case 3: tabs = Array(repeating: false, count: cols); default: break }
        case UInt8(ascii: "h"), UInt8(ascii: "l"):
            for i in 0..<paramCount { if params[i] == 4 { insertMode = b == UInt8(ascii: "h") } else if params[i] == 20 { newlineMode = b == UInt8(ascii: "h") } }
        case UInt8(ascii: "r"):
            let a = number(0) - 1, z = min(rows, number(1, rows)) - 1
            if a < z { top = a; bottom = z; move(0, 0) }
        case UInt8(ascii: "s"): save()
        case UInt8(ascii: "u"): restore()
        case UInt8(ascii: "c"): if number(0, 0, least: 0) == 0 { reply("\u{1b}[?62;22c") }
        case UInt8(ascii: "n"):
            switch number(0, 0, least: 0) {
            case 5: reply("\u{1b}[0n")
            case 6: reply("\u{1b}[\((origin ? y - top : y) + 1);\(x + 1)R")
            default: break
            }
        default: break
        }
    }

    private func mode(_ n: Int, _ on: Bool) {
        switch n {
        case 1: cursorKeys = on
        case 6: origin = on; move(0, 0)
        case 7: autowrap = on; if !on { pending = false }
        case 25: cursorVisible = on
        case 47, 1047: alternate(on)
        case 1048: on ? save() : restore()
        case 1049: if on { if !isAlternate { save() }; alternate(true) } else if isAlternate { alternate(false); restore() }
        case 2004: if !on, watch.waits { watch.finished(self) }; bracketedPaste = on   // a shell says so when a line is finished, before it leaves it
        default: break
        }
    }

    private func alternate(_ on: Bool) {
        if on {
            guard alt == nil else { return grid.clear(pen.bg) }
            let g = TermGrid(cols: cols, rows: rows)
            alt = g; grid = g
        } else {
            guard alt != nil else { return }
            alt = nil; grid = main
        }
        top = 0; bottom = rows - 1; pending = false
    }

    private func style() {
        if paramCount == 0 { pen = TermCell(); return }
        var i = 0
        while i < paramCount {
            let n = max(0, params[i])
            switch n {
            case 0: pen = TermCell()
            case 1: pen.flags |= TermFlag.bold
            case 2: pen.flags |= TermFlag.dim
            case 3: pen.flags |= TermFlag.italic
            case 4:
                pen.flags |= TermFlag.underline
                if i + 1 < paramCount, joined & 1 << UInt32(i + 1) != 0, params[i + 1] == 0 { pen.flags &= ~TermFlag.underline }
            case 7: pen.flags |= TermFlag.inverse
            case 8: pen.flags |= TermFlag.hidden
            case 9: pen.flags |= TermFlag.strike
            case 21: pen.flags |= TermFlag.underline
            case 22: pen.flags &= ~(TermFlag.bold | TermFlag.dim)
            case 23: pen.flags &= ~TermFlag.italic
            case 24: pen.flags &= ~TermFlag.underline
            case 27: pen.flags &= ~TermFlag.inverse
            case 28: pen.flags &= ~TermFlag.hidden
            case 29: pen.flags &= ~TermFlag.strike
            case 30...37: pen.fg = TermColour.palette | UInt32(n - 30)
            case 39: pen.fg = 0
            case 40...47: pen.bg = TermColour.palette | UInt32(n - 40)
            case 49: pen.bg = 0
            case 90...97: pen.fg = TermColour.palette | UInt32(n - 90 + 8)
            case 100...107: pen.bg = TermColour.palette | UInt32(n - 100 + 8)
            case 38, 48, 58:
                let (colour, next) = extended(i)
                if let colour { if n == 38 { pen.fg = colour } else if n == 48 { pen.bg = colour } }
                i = next
                continue
            default: break
            }
            i += 1
            while i < paramCount, joined & 1 << UInt32(i) != 0 { i += 1 }
        }
    }

    /// `38;5;n`, `38;2;r;g;b` and the colon forms, with or without the colour space. Gives the place after it.
    private func extended(_ i: Int) -> (UInt32?, Int) {
        var end = i + 1
        let colons = end < paramCount && joined & 1 << UInt32(end) != 0
        if colons { while end < paramCount, joined & 1 << UInt32(end) != 0 { end += 1 } } else { end = paramCount }
        guard i + 1 < end else { return (nil, i + 1) }
        func byte(_ at: Int) -> UInt32 { UInt32(min(255, max(0, params[at]))) }
        switch params[i + 1] {
        case 5:
            guard i + 2 < end else { return (nil, end) }
            return (TermColour.palette | byte(i + 2), colons ? end : i + 3)
        case 2:
            let at = colons && end - i >= 6 ? i + 3 : i + 2
            guard at + 2 < end else { return (nil, end) }
            return (TermColour.rgb | byte(at) << 16 | byte(at + 1) << 8 | byte(at + 2), colons ? end : at + 3)
        default: return (nil, colons ? end : i + 2)
        }
    }

    /// Only the title is taken. The clipboard (52), links (8), colours and everything else are left alone.
    private func oscDone() {
        guard !oscTooLong, let semicolon = osc.firstIndex(of: 0x3B), let n = Int(String(decoding: osc[..<semicolon], as: UTF8.self)), n == 0 || n == 2 else { return }
        let words = String(decoding: osc[(semicolon + 1)...], as: UTF8.self).unicodeScalars.filter {
            switch $0.properties.generalCategory { case .control, .format, .lineSeparator, .paragraphSeparator: false; default: true }
        }
        title = String(String(String.UnicodeScalarView(words)).prefix(200))
    }

    // MARK: - Writing

    private func putAscii(_ p: UnsafePointer<UInt8>, _ n: Int) {
        lastPrinted = UInt32(p[n - 1])
        if insertMode || (shifted ? g1 : g0) { for i in 0..<n { put(UInt32(p[i])) }; return }
        var i = 0
        while i < n {
            if pending { nextRow() }
            let m = min(n - i, cols - x), r = grid.row(y)
            if grid.hasWide { mend(r, x, x + m) }
            var cell = pen
            let to = r + x, from = p + i
            for k in 0..<m { cell.ch = UInt32(from[k]); to[k] = cell }
            i += m; x += m
            grid.touch(y, upTo: x)
            if x == cols {
                x = cols - 1
                if autowrap { pending = true } else if i < n { r[x].ch = UInt32(p[n - 1]); return }
            }
        }
    }

    /// Characters about to be written over `a ..< b` may cut a wide one in half: the half left over becomes blank.
    private func mend(_ r: UnsafeMutablePointer<TermCell>, _ a: Int, _ b: Int) {
        if a > 0, r[a].flags & TermFlag.tail != 0 { r[a - 1].ch = 32; r[a - 1].flags &= TermFlag.style }
        if b < cols, r[b].flags & TermFlag.tail != 0 { r[b].flags &= TermFlag.style }
    }

    private static let drawing: [UInt32] = [   // ` to ~ in the line-drawing set
        0x25C6, 0x2592, 0x2409, 0x240C, 0x240D, 0x240A, 0xB0, 0xB1, 0x2424, 0x240B, 0x2518, 0x2510, 0x250C, 0x2514, 0x253C, 0x23BA,
        0x23BB, 0x2500, 0x23BC, 0x23BD, 0x251C, 0x2524, 0x2534, 0x252C, 0x2502, 0x2264, 0x2265, 0x3C0, 0x2260, 0xA3, 0xB7,
    ]

    private func put(_ char: UInt32) {
        var c = char
        if c >= 0x80 && c < 0xA0 { return }   // control characters in their long form
        if c >= 0x60, c < 0x7F, shifted ? g1 : g0 { c = Self.drawing[Int(c - 0x60)] }
        let w = TermWidth.of(c)
        if w == 0 { return mark(c) }
        lastPrinted = char
        if pending { nextRow() }
        if w == 2, x == cols - 1 {
            guard autowrap else { return }
            grid.erase(y, x, cols, pen.bg)
            grid.row(y)[x].flags |= TermFlag.spacer
            grid.touch(y, upTo: cols)
            nextRow()
        }
        if insertMode { shift(right: min(w, cols - x)) }
        let r = grid.row(y)
        if grid.hasWide { mend(r, x, x + w) }
        var cell = pen
        cell.ch = c
        if w == 2 {
            grid.hasWide = true
            cell.flags |= TermFlag.wide
            r[x] = cell
            cell.ch = 32; cell.flags = pen.flags | TermFlag.tail
            r[x + 1] = cell
        } else { r[x] = cell }
        x += w
        grid.touch(y, upTo: x)
        if x >= cols { x = cols - 1; pending = autowrap }
    }

    /// A mark goes on the character before it.
    private func mark(_ m: UInt32) {
        var at = pending ? x : x - 1
        guard at >= 0 else { return }
        let r = grid.row(y)
        if r[at].flags & TermFlag.tail != 0, at > 0 { at -= 1 }
        guard at < grid.used(y) else { return }
        if r[at].marks == 0, r[at].flags & TermFlag.wide == 0, let one = marks.compose(r[at].ch, m), TermWidth.of(one) == 1 { r[at].ch = one }
        else { r[at].marks = marks.adding(m, to: r[at].marks) }
    }

    /// The text goes on in the next row: the two stay one line.
    private func nextRow() {
        grid.setWraps(y, true)
        x = 0
        lineFeed()
    }

    @inline(__always) private func lineFeed() {
        pending = false
        if y == bottom { scrollUp() } else if y < rows - 1 { y += 1 }
    }

    /// The top row leaves. From the top of the normal screen it goes to the lines above.
    @inline(__always) private func scrollUp() {
        if top == 0, alt == nil { history.append(grid.row(0), used: grid.used(0), wraps: grid.wraps(0)) }
        grid.scrollUp(top, bottom, pen.bg)
    }

    private func tab(_ n: Int) {
        pending = false
        var left = abs(n)
        while left > 0 {
            if n > 0 { guard x < cols - 1 else { return }; repeat { x += 1 } while x < cols - 1 && !tabs[x] }
            else { guard x > 0 else { return }; repeat { x -= 1 } while x > 0 && !tabs[x] }
            left -= 1
        }
    }

    private func move(_ row: Int, _ col: Int) {
        pending = false
        x = min(max(0, col), cols - 1)
        y = origin ? min(max(0, row) + top, bottom) : min(max(0, row), rows - 1)
    }

    private func eraseDisplay(_ n: Int) {
        pending = false
        switch n {
        case 0: grid.erase(y, x, cols, pen.bg); for r in (y + 1)..<max(y + 1, rows) { grid.erase(r, 0, cols, pen.bg) }
        case 1: for r in 0..<y { grid.erase(r, 0, cols, pen.bg) }; grid.erase(y, 0, x + 1, pen.bg)
        case 2: grid.clear(pen.bg)
        case 3: if alt == nil { history.clear() }
        default: break
        }
    }

    private func eraseLine(_ n: Int) {
        pending = false
        switch n { case 0: grid.erase(y, x, cols, pen.bg); case 1: grid.erase(y, 0, x + 1, pen.bg); case 2: grid.erase(y, 0, cols, pen.bg); default: break }
    }

    private func shift(right n: Int) {
        guard n > 0 else { return }
        let r = grid.row(y)
        if grid.hasWide { mend(r, x, cols); if r[cols - n].flags & TermFlag.tail != 0 { r[cols - n - 1].ch = 32; r[cols - n - 1].flags &= TermFlag.style } }
        if cols - x > n { memmove(r + x + n, r + x, (cols - x - n) * MemoryLayout<TermCell>.stride) }
        grid.touch(y, upTo: cols)
        grid.setWraps(y, false)
        (r + x).update(repeating: TermCell(bg: pen.bg), count: n)
    }
    private func shift(left n: Int) {
        guard n > 0 else { return }
        let r = grid.row(y)
        if grid.hasWide { mend(r, x, x + n < cols ? x + n : cols) }
        if cols - x > n { memmove(r + x, r + x + n, (cols - x - n) * MemoryLayout<TermCell>.stride) }
        grid.touch(y, upTo: cols)
        grid.setWraps(y, false)
        (r + cols - n).update(repeating: TermCell(bg: pen.bg), count: n)
    }

    private func save() {
        let s = Saved(x: x, y: y, pen: pen, pending: pending, origin: origin, g0: g0, g1: g1, shifted: shifted)
        if isAlternate { savedAlt = s } else { saved = s }
    }
    private func restore() {
        let s = isAlternate ? savedAlt : saved
        x = min(s.x, cols - 1); y = min(s.y, rows - 1); pen = s.pen; pending = s.pending && x == cols - 1; origin = s.origin
        g0 = s.g0; g1 = s.g1; shifted = s.shifted
    }

    private func softReset() {
        pen = TermCell(); top = 0; bottom = rows - 1; origin = false; insertMode = false; autowrap = true
        cursorVisible = true; cursorKeys = false; keypadKeys = false; g0 = false; g1 = false; shifted = false; pending = false; cursorShape = 0
        saved = Saved(); savedAlt = Saved()
    }
    private func reset() {
        alternate(false)
        softReset()
        newlineMode = false; bracketedPaste = false
        grid.clear(0); x = 0; y = 0
        tabs = (0..<cols).map { $0 % 8 == 0 }
    }

    /// After a program ended without tidying up: the text stays, and keys work as usual again.
    func tidyAfterExit() { alternate(false); softReset(); bracketedPaste = false; version &+= 1 }

    /// Empties the lines above and moves the cursor's own row to the top.
    func clearAll() {
        guard !isAlternate else { return }
        history.clear()
        while y > 0 { grid.scrollUp(0, rows - 1, 0); y -= 1 }
        for r in 1..<max(1, rows) { grid.erase(r, 0, cols, 0) }
        version &+= 1
    }

    // MARK: - A new size

    func resize(cols newCols: Int, rows newRows: Int) {
        let c = min(max(newCols, Self.colsRange.lowerBound), Self.colsRange.upperBound)
        let r = min(max(newRows, Self.rowsRange.lowerBound), Self.rowsRange.upperBound)
        guard c != cols || r != rows else { return }
        // Full-screen programs draw themselves again, so their screen is only cut or widened.
        var fresh: TermGrid?
        if let old = alt {
            let g = TermGrid(cols: c, rows: r)
            g.hasWide = old.hasWide
            for i in 0..<min(rows, r) {
                g.row(i).update(from: old.row(i), count: min(cols, c))
                g.touch(i, upTo: min(cols, c))
                if g.row(i)[c - 1].flags & TermFlag.wide != 0 { g.row(i)[c - 1] = TermCell() }
            }
            fresh = g
        }
        let away = alt != nil
        var cx = away ? saved.x : x, cy = away ? saved.y : y, waits = away ? saved.pending : pending
        cy = min(cy, rows - 1); cx = min(cx, cols - 1)
        reflow(c, r, &cx, &cy, &waits)
        cols = c; rows = r
        if let fresh {
            alt = fresh; grid = fresh
            saved.x = cx; saved.y = cy; saved.pending = waits
            x = min(x, c - 1); y = min(y, r - 1); pending = false
        } else {
            grid = main; x = cx; y = cy; pending = waits
            saved.x = min(saved.x, c - 1); saved.y = min(saved.y, r - 1)
        }
        top = 0; bottom = r - 1
        if c > tabs.count { tabs += (tabs.count..<c).map { $0 % 8 == 0 } } else { tabs.removeLast(tabs.count - c) }
        version &+= 1
    }

    /// The normal screen's lines, cut again for the new width; what no longer fits goes up, and comes back when it does.
    private func reflow(_ c: Int, _ r: Int, _ cx: inout Int, _ cy: inout Int, _ waits: inout Bool) {
        var last = cy
        for i in stride(from: rows - 1, to: cy, by: -1) where main.used(i) > 0 { last = i; break }
        let wasFull = last == rows - 1
        var list: [[TermCell]] = [], now = history.isOpen ? history.takeLast() : []
        var atLine = 0, atCell = 0
        for i in 0...last {
            let row = main.row(i), goesOn = main.wraps(i)
            var n = goesOn ? cols : main.used(i)
            if goesOn, row[cols - 1].flags & TermFlag.spacer != 0 { n -= 1 }
            if i == cy {
                atLine = list.count; atCell = now.count + cx + (waits ? 1 : 0)
                if !goesOn { n = max(n, min(cols, cx + (waits ? 1 : 0))) }
            }
            now.append(contentsOf: UnsafeBufferPointer(start: row, count: n))
            if !goesOn || i == last { list.append(now); now = [] }
        }
        history.setCols(c)
        // Each row: which line, and from where to where in it.
        struct Cut { var line: Int, from: Int, to: Int, goesOn: Bool }
        func cut(_ cells: [TermCell], _ line: Int) -> [Cut] {
            var out: [Cut] = [], from = 0
            while cells.count - from > c {
                var to = from + c
                if cells[to - 1].flags & TermFlag.wide != 0 { to -= 1 }
                out.append(Cut(line: line, from: from, to: to, goesOn: true))
                from = to
            }
            return out + [Cut(line: line, from: from, to: cells.count, goesOn: false)]
        }
        var cuts = list.enumerated().flatMap { cut($1, $0) }
        if wasFull {
            while cuts.count < r, let n = history.lastRows, n <= r - cuts.count {
                let cells = history.takeLast()
                for i in cuts.indices { cuts[i].line += 1 }
                list.insert(cells, at: 0); atLine += 1
                cuts = cut(cells, 0) + cuts
            }
        }
        var row = cuts.lastIndex { $0.line == atLine && $0.from <= atCell } ?? 0
        var col = atCell - cuts[row].from
        waits = col >= c
        if waits { col = c - 1 }
        let g = TermGrid(cols: c, rows: r)
        g.hasWide = main.hasWide
        let up = max(0, min(cuts.count - r, row))
        let line = UnsafeMutablePointer<TermCell>.allocate(capacity: c)
        defer { line.deallocate() }
        for (i, k) in cuts.enumerated() where i - up < r {
            line.update(repeating: TermCell(), count: c)
            for j in k.from..<k.to { line[j - k.from] = list[k.line][j] }
            if k.goesOn, k.to - k.from < c { line[c - 1].flags |= TermFlag.spacer }
            if i < up { history.append(line, used: k.to - k.from, wraps: k.goesOn); continue }
            g.row(i - up).update(from: line, count: c)
            g.touch(i - up, upTo: k.goesOn ? c : k.to - k.from)
            g.setWraps(i - up, k.goesOn)
        }
        row -= up
        main = g; cx = col; cy = row
    }
}
