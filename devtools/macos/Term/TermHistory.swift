import Foundation

/// The lines that have left the top of the screen, packed: the text as UTF-8 plus one 12-byte run for each change of
/// colour. A coloured log line of 130 characters takes about 250 bytes instead of 2 KB as cells.
///
/// It holds whole lines, not rows, so a new window width only changes how they are cut. Rows are numbered from the start of
/// the session and keep their number when older ones go; `firstRow` is the oldest still here.
///
/// Memory is bounded twice: by the number of lines, and by `bytesLimit` for very long ones.
final class TermHistory {
    struct Run { var start: UInt16, flags: UInt16, fg: UInt32, bg: UInt32 }

    private struct Line {
        var page: Int, at: Int32
        var bytes: Int32, runs: Int32, cells: Int32
        /// Every character is one byte; every character is one column.
        var ascii: Bool, narrow: Bool
        /// The next line is the rest of this one, cut because it was too long.
        var glued: Bool
        /// Number of the row after its last one.
        var endRow: Int
    }

    private final class Page {
        let memory: UnsafeMutableRawPointer, size: Int
        var used = 0
        init(_ size: Int) { self.size = size; memory = .allocate(byteCount: size, alignment: 16) }
        deinit { memory.deallocate() }
    }

    static let pageSize = 256 * 1024
    /// A line longer than this is kept as several, glued together again when copied.
    static let longest = 16 * 1024

    private(set) var limit: Int, bytesLimit: Int
    private(set) var cols: Int
    private let marks: TermMarks

    private var lines: [Line] = []   // a ring once it is full
    private var head = 0
    private(set) var count = 0
    private var pages: [Page] = [], firstPage = 0
    private var spare: Page?
    /// Text, colours and the list of lines.
    private(set) var bytes = 0
    private(set) var firstRow = 0
    /// Lines that had to go, because of either limit.
    private(set) var dropped = 0

    // The line being written: rows are added to it until one does not continue on the next.
    private var openText: [UInt8] = [], openRuns: [Run] = []
    private var openCells = 0, openRows = 0
    private var openAscii = true, openNarrow = true
    private(set) var isOpen = false

    init(cols: Int, marks: TermMarks, limit: Int = 10_000, bytesLimit: Int = 32 << 20) {
        self.cols = cols; self.marks = marks
        self.limit = max(1, limit); self.bytesLimit = max(Self.pageSize, bytesLimit)
    }

    /// Number of the row after the last one here: the first row of the screen.
    var endRow: Int { closedEnd + openRows }
    private var closedEnd: Int { count == 0 ? firstRow : line(count - 1).endRow }
    /// Memory in use for text, colours and the list of lines.
    var footprint: Int { pages.reduce(0) { $0 + $1.size } + (spare?.size ?? 0) + lines.capacity * MemoryLayout<Line>.stride + openText.capacity }

    @inline(__always) private func line(_ i: Int) -> Line {
        let at = head + i
        return lines[at < lines.count ? at : at - lines.count]
    }

    // MARK: Adding

    /// Adds one row of the screen. `wraps`: the next row continues it, so all of `cols` columns count.
    func append(_ row: UnsafePointer<TermCell>, used: Int, wraps: Bool) {
        isOpen = true
        openRows += 1
        let n = wraps ? cols : used
        openText.reserveCapacity(openText.count + n)
        var last = openRuns.last.map { TermCell(fg: $0.fg, bg: $0.bg, flags: $0.flags) } ?? TermCell()
        var at = openCells
        for i in 0..<n {
            let c = row[i]
            if c.flags & (TermFlag.tail | TermFlag.spacer) != 0 {
                if c.flags & TermFlag.tail != 0 { at += 1 }
                continue
            }
            if !c.sameStyle(last) {
                openRuns.append(Run(start: UInt16(truncatingIfNeeded: at), flags: c.flags & TermFlag.style, fg: c.fg, bg: c.bg))
                last = c
            }
            if c.ch < 0x80 && c.marks == 0 {
                openText.append(UInt8(truncatingIfNeeded: c.ch))
            } else {
                openAscii = false
                if c.flags & TermFlag.wide != 0 { openNarrow = false }
                Self.encode(c.ch, &openText)
                if c.marks != 0 { for m in marks.list(c.marks) { Self.encode(m, &openText) } }
            }
            at += 1
        }
        openCells = at
        if !wraps { close(glued: false) } else if openCells + cols > Self.longest { close(glued: true) }
    }

    private static func encode(_ c: UInt32, _ out: inout [UInt8]) {
        switch c {
        case 0..<0x80: out.append(UInt8(c))
        case 0x80..<0x800: out.append(UInt8(0xC0 | c >> 6)); out.append(UInt8(0x80 | c & 63))
        case 0x800..<0x10000: out.append(UInt8(0xE0 | c >> 12)); out.append(UInt8(0x80 | c >> 6 & 63)); out.append(UInt8(0x80 | c & 63))
        default: out.append(UInt8(0xF0 | c >> 18 & 7)); out.append(UInt8(0x80 | c >> 12 & 63)); out.append(UInt8(0x80 | c >> 6 & 63)); out.append(UInt8(0x80 | c & 63))
        }
    }

    /// The open line goes into a page and its place in the list.
    private func close(glued: Bool) {
        let textRoom = (openText.count + 3) & ~3, need = textRoom + openRuns.count * MemoryLayout<Run>.stride
        if pages.last.map({ $0.size - $0.used < need }) ?? true {
            if need <= Self.pageSize { pages.append(spare ?? Page(Self.pageSize)); spare = nil } else { pages.append(Page(need)) }
        }
        let page = pages[pages.count - 1]
        openText.withUnsafeBytes { if let b = $0.baseAddress { (page.memory + page.used).copyMemory(from: b, byteCount: $0.count) } }
        openRuns.withUnsafeBytes { if let b = $0.baseAddress { (page.memory + page.used + textRoom).copyMemory(from: b, byteCount: $0.count) } }
        let new = Line(page: firstPage + pages.count - 1, at: Int32(page.used), bytes: Int32(openText.count), runs: Int32(openRuns.count),
                       cells: Int32(openCells), ascii: openAscii, narrow: openNarrow, glued: glued, endRow: closedEnd + openRows)
        page.used += need
        bytes += need + MemoryLayout<Line>.stride
        if count == limit { dropFirst() }
        if count == lines.count { grow() }
        let at = head + count
        lines[at < lines.count ? at : at - lines.count] = new
        count += 1
        while bytes > bytesLimit, count > 1 { dropFirst() }
        clearOpen()
        isOpen = glued
    }

    private func clearOpen() {
        if openText.capacity > 64 * 1024 { openText = [] } else { openText.removeAll(keepingCapacity: true) }
        openRuns.removeAll(keepingCapacity: openRuns.capacity < 4096)
        openCells = 0; openRows = 0; openAscii = true; openNarrow = true
        isOpen = false
    }

    private func grow() {
        let size = min(limit, max(256, lines.count * 2))
        var next: [Line] = []
        next.reserveCapacity(size)
        for i in 0..<count { next.append(line(i)) }
        let blank = Line(page: 0, at: 0, bytes: 0, runs: 0, cells: 0, ascii: true, narrow: true, glued: false, endRow: 0)
        next.append(contentsOf: repeatElement(blank, count: size - count))
        lines = next; head = 0
    }

    private func dropFirst() {
        let old = line(0)
        firstRow = old.endRow
        bytes -= Self.room(old)
        head += 1; if head == lines.count { head = 0 }
        count -= 1
        dropped += 1
        let keep = count == 0 ? firstPage + pages.count - 1 : line(0).page
        while firstPage < keep {
            let p = pages.removeFirst(); firstPage += 1
            if p.size == Self.pageSize { p.used = 0; spare = p }
        }
    }
    private static func room(_ l: Line) -> Int { (Int(l.bytes) + 3) & ~3 + Int(l.runs) * MemoryLayout<Run>.stride + MemoryLayout<Line>.stride }

    /// Other limits from now on. With lower ones the oldest lines go at once.
    func setLimits(lines: Int, bytes most: Int) {
        limit = max(1, lines); bytesLimit = max(Self.pageSize, most)
        let before = count
        while count > limit || (bytes > bytesLimit && count > 1) { dropFirst() }
        guard count < before else { return }
        self.lines = (0..<count).map(line); head = 0   // the list gives its room back too
    }

    func clear() {
        firstRow = endRow
        dropped += count
        firstPage += pages.count
        pages = []; spare = nil; lines = []; head = 0; count = 0; bytes = 0
        clearOpen()
    }

    // MARK: Taking lines back (a new size)

    /// Rows of the last line when it is finished and whole.
    var lastRows: Int? {
        guard !isOpen, count > 0 else { return nil }
        let l = line(count - 1)
        if count > 1, line(count - 2).glued { return nil }
        return l.endRow - (count > 1 ? line(count - 2).endRow : firstRow)
    }

    /// Takes the last line out: the open one, or else the last finished one.
    func takeLast() -> [TermCell] {
        var out: [TermCell] = []
        if isOpen {
            withOpen { l, base in walk(l, base) { c, _, _ in out.append(c); return true } }
            clearOpen()
            isOpen = count > 0 && line(count - 1).glued
        } else if count > 0 {
            let l = line(count - 1)
            walk(l, pages[l.page - firstPage].memory + Int(l.at)) { c, _, _ in out.append(c); return true }
            count -= 1
            bytes -= Self.room(l)
            if l.page == firstPage + pages.count - 1 { pages[pages.count - 1].used = Int(l.at) }
        }
        return out
    }

    /// Cuts every line anew for this width. Rows keep the number of the oldest one.
    func setCols(_ c: Int) {
        guard c != cols else { return }
        cols = c
        var end = firstRow
        for i in 0..<count {
            let l = line(i)
            end += rows(of: l, pages[l.page - firstPage].memory + Int(l.at))
            let at = head + i
            lines[at < lines.count ? at : at - lines.count].endRow = end
        }
        if openCells > 0 { withOpen { l, base in openRows = rows(of: l, base) } }
    }

    private func rows(of l: Line, _ base: UnsafeMutableRawPointer) -> Int {
        if l.narrow { return max(1, (Int(l.cells) + cols - 1) / cols) }
        if l.cells <= cols { return 1 }
        var last = 0
        walk(l, base) { _, row, _ in last = row; return true }
        return last + 1
    }

    // MARK: Reading

    private func withOpen(_ body: (Line, UnsafeMutableRawPointer) -> Void) {
        let text = (openText.count + 3) & ~3
        let l = Line(page: 0, at: 0, bytes: Int32(openText.count), runs: Int32(openRuns.count), cells: Int32(openCells),
                     ascii: openAscii, narrow: openNarrow, glued: false, endRow: 0)
        let p = UnsafeMutableRawPointer.allocate(byteCount: max(16, text + openRuns.count * MemoryLayout<Run>.stride), alignment: 16)
        defer { p.deallocate() }
        openText.withUnsafeBytes { if let b = $0.baseAddress { p.copyMemory(from: b, byteCount: $0.count) } }
        openRuns.withUnsafeBytes { if let b = $0.baseAddress { (p + text).copyMemory(from: b, byteCount: $0.count) } }
        body(l, p)
    }

    /// One row, `cols` cells. False when there is no such row (then it is blank). `wraps`: it goes on in the next row.
    @discardableResult
    func read(row: Int, into out: UnsafeMutablePointer<TermCell>, wraps: inout Bool) -> Bool {
        out.update(repeating: TermCell(), count: cols)
        wraps = false
        guard row >= firstRow, row < endRow else { return false }
        if row >= closedEnd {
            let k = row - closedEnd
            withOpen { l, base in copy(l, base, k, out, goesOn: true) }
            wraps = true   // it goes on in the next row, or on the screen
            return true
        }
        var lo = 0, hi = count - 1
        while lo < hi { let mid = (lo + hi) / 2; if line(mid).endRow > row { hi = mid } else { lo = mid + 1 } }
        let l = line(lo), start = lo == 0 ? firstRow : line(lo - 1).endRow
        wraps = row + 1 < l.endRow || l.glued
        copy(l, pages[l.page - firstPage].memory + Int(l.at), row - start, out, goesOn: wraps)
        return true
    }

    /// A row as a place in the text, which stays good when the width changes. For lines with wide characters it may be a row off.
    func place(ofRow row: Int) -> (line: Int, cell: Int)? {
        guard row >= firstRow, row < endRow else { return nil }
        if row >= closedEnd { return (dropped + count, (row - closedEnd) * cols) }
        var lo = 0, hi = count - 1
        while lo < hi { let mid = (lo + hi) / 2; if line(mid).endRow > row { hi = mid } else { lo = mid + 1 } }
        return (dropped + lo, (row - (lo == 0 ? firstRow : line(lo - 1).endRow)) * cols)
    }
    func row(ofLine n: Int, cell: Int) -> Int {
        let i = n - dropped
        guard i >= 0 else { return firstRow }
        guard i < count else { return min(endRow, closedEnd + cell / cols) }
        return min(line(i).endRow - 1, (i == 0 ? firstRow : line(i - 1).endRow) + cell / cols)
    }

    private func copy(_ l: Line, _ base: UnsafeMutableRawPointer, _ k: Int, _ out: UnsafeMutablePointer<TermCell>, goesOn: Bool) {
        guard l.ascii else {
            var end = 0
            walk(l, base) { c, row, col in
                if row == k { out[col] = c; end = col + 1 }
                return row <= k
            }
            if goesOn { for i in end..<cols { out[i].flags |= TermFlag.spacer } }   // left empty, not blanks of the text
            return
        }
        let text = base.assumingMemoryBound(to: UInt8.self), from = k * cols, to = min(Int(l.cells), from + cols)
        if goesOn { for i in max(0, to - from)..<cols { out[i].flags |= TermFlag.spacer } }
        guard from < to else { return }
        for i in from..<to { out[i - from].ch = UInt32(text[i]) }
        let runs = (base + (Int(l.bytes) + 3) & ~3).assumingMemoryBound(to: Run.self), n = Int(l.runs)
        for r in 0..<n {
            let a = max(from, Int(runs[r].start)), b = min(to, r + 1 < n ? Int(runs[r + 1].start) : to)
            if a >= to { break }
            guard a < b else { continue }
            for i in a..<b { out[i - from].fg = runs[r].fg; out[i - from].bg = runs[r].bg; out[i - from].flags = runs[r].flags }
        }
    }

    /// Every cell of a line with the row and column it falls on, cut the way the screen cuts. Stops when `each` says so.
    private func walk(_ l: Line, _ base: UnsafeMutableRawPointer, _ each: (TermCell, Int, Int) -> Bool) {
        let text = base.assumingMemoryBound(to: UInt8.self), size = Int(l.bytes)
        let runs = (base + (size + 3) & ~3).assumingMemoryBound(to: Run.self), runCount = Int(l.runs)
        var i = 0, at = 0, r = 0, row = 0, col = 0
        var style = TermCell()
        while i < size {
            var c = UInt32(text[i]); i += 1
            func more() -> UInt32 { guard i < size else { return 0 }; defer { i += 1 }; return UInt32(text[i]) & 63 }
            if c >= 0xF0 { c = (c & 7) << 18 | more() << 12; c |= more() << 6; c |= more() }
            else if c >= 0xE0 { c = (c & 15) << 12 | more() << 6; c |= more() }
            else if c >= 0xC0 { c = (c & 31) << 6 | more() }
            while r < runCount, Int(runs[r].start) <= at { style.fg = runs[r].fg; style.bg = runs[r].bg; style.flags = runs[r].flags; r += 1 }
            var cell = style
            cell.ch = c
            // Marks follow their letter.
            while i < size, text[i] >= 0xC0 {
                let from = i
                var m = UInt32(text[i]); i += 1
                if m >= 0xF0 { m = (m & 7) << 18 | more() << 12; m |= more() << 6; m |= more() }
                else if m >= 0xE0 { m = (m & 15) << 12 | more() << 6; m |= more() }
                else { m = (m & 31) << 6 | more() }
                guard TermWidth.of(m) == 0 else { i = from; break }
                cell.marks = marks.adding(m, to: cell.marks)
            }
            let w = TermWidth.of(c) == 2 && cols > 1 ? 2 : 1
            if col + w > cols { row += 1; col = 0 }
            if w == 2 { cell.flags |= TermFlag.wide }
            guard each(cell, row, col) else { return }
            if w == 2 {
                var t = style; t.flags |= TermFlag.tail
                guard each(t, row, col + 1) else { return }
            }
            col += w; at += w
        }
    }
}
