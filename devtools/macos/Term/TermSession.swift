import Foundation
import os
import Synchronization

/// One tab: a program, and the terminal it writes to. Bytes are read and worked on away from the main thread, in pieces; the
/// window takes a copy of the rows it shows when it is about to draw, so the two share the lock for well under a millisecond.
final class TermSession {
    /// This Mac, a name of ~/.ssh/config, or a server saved here.
    enum Kind: Equatable {
        case local, server(String), saved(TermServer)
        /// What tells one place from another; a saved server stays the same one when it is edited.
        var id: String { switch self { case .local: "local"; case .server(let h): "config:" + h; case .saved(let s): "saved:" + s.id } }
        /// The server's name; nil for this Mac.
        var server: String? { switch self { case .local: nil; case .server(let h): h; case .saved(let s): s.name } }
    }
    private(set) var kind: Kind
    private(set) var launch: TermLaunch
    private(set) var pty: TermPty?
    /// Exit code once the program is gone. Main thread.
    private(set) var ended: Int32?
    /// How the connection to a server comes along; nil once its shell is there, and for this Mac. Main thread.
    private(set) var connect: TermConnect?
    /// There was something to read from this server, now or before. Main thread.
    private(set) var hasSpoken = false
    private var dial: TermDial?
    /// Main thread. Why the password that is kept was not used; and one that was typed and that the server took.
    var onNews: (TermPass.News) -> Void = { _ in }, onTyped: ([UInt8], String) -> Void = { _, _ in }, onPhrase: ([UInt8], TermPassKey) -> Void = { _, _ in }
    private weak var pass: TermPass?
    /// The password of this key file is kept now.
    func again(_ id: String) { pass?.again(id) }
    /// The connection is made, but the server does not answer; still there after it has ended for that. Main thread.
    private(set) var link: TermLink?
    /// The connection is gone, or as good as gone: not signed out of, but lost.
    var isLost: Bool { link?.state == .lost }
    var isWaiting: Bool { link?.state == .waiting }
    /// What is typed goes somewhere.
    var takes: Bool { ended == nil && !isLost }
    /// Main thread: a connection that counted as lost is there again.
    var onBack: () -> Void = {}
    /// Typed while the server did not answer. It is sent when the server does, and thrown away when the connection is lost: what was meant for
    /// that moment must not run at another one.
    private var held: [[UInt8]] = []
    var isHolding: Bool { !held.isEmpty }
    /// Keys were pressed that went nowhere.
    private(set) var dropped = false
    var isConnecting: Bool { connect.map { $0.end == nil } ?? false }

    /// Main thread: there is something new to draw. Called once, then not again until `take` was called.
    var onOutput: () -> Void = {}
    /// Main thread: the title changed, or the program ended.
    var onChange: () -> Void = {}
    /// Main thread: a command was run at a shell's prompt. Never one with a secret in it that could be told.
    var onRan: (String) -> Void = { _ in }

    private let core: TermCore
    private let lock = OSAllocatedUnfairLock()
    private let queue = DispatchQueue(label: "term.read", qos: .userInitiated)
    private let told = Atomic<Bool>(false), watched = Atomic<Bool>(false)
    private var title = ""

    // What the window remembers for each tab. Main thread.
    /// First row shown while scrolled back; nil follows the output.
    var anchor: Int?
    var selection: TermSelection?

    init(_ kind: Kind, _ launch: TermLaunch, cols: Int = 100, rows: Int = 30, keep: TermKeep = TermKeep()) {
        self.kind = kind; self.launch = launch
        core = TermCore(cols: cols, rows: rows, limit: keep.lines, bytesLimit: keep.megabytes << 20)
        core.watch.onRan = { [weak self] c in DispatchQueue.main.async { self?.onRan(c) } }
    }
    /// Whether commands are looked for at all.
    var records: Bool { get { with { $0.watch.on } } set { with { $0.watch.on = newValue } } }

    /// The server was edited: its new name now, its new address at the next start.
    func become(_ k: Kind, _ l: TermLaunch) { kind = k; launch = l }
    func keep(_ k: TermKeep) { with { $0.history.setLimits(lines: k.lines, bytes: k.megabytes << 20) } }

    /// Starts the program, again after it ended. False when it could not be started.
    @discardableResult
    func start() -> Bool {
        guard pty == nil else { return true }
        let (c, r) = with { ($0.cols, $0.rows) }
        let d = launch.isServer ? TermDial(queue: queue) : nil
        let minded = launch.minding()
        guard let p = TermPty(d?.launch(minded, pulse: true) ?? minded, cols: c, rows: r, queue: queue) else { return false }
        ended = nil; dial = d; connect = d?.first; link = nil; held = []; dropped = false
        with { core in
            core.tidyAfterExit()
            core.reply = { [weak p] in p?.answer($0) }
        }
        d?.onText = { [weak self] b in b.withUnsafeBufferPointer { self?.take($0.baseAddress!, $0.count) } }
        d?.onChange = { [weak self, weak d] n in
            guard let self, let d, self.dial === d, self.pty === p else { return }
            self.connect = n
            if n?.spoke != false { self.hasSpoken = true }
            self.onChange()
        }
        d?.onLink = { [weak self, weak d] l in if let self, let d, self.dial === d, self.pty === p { self.turn(l) } }
        if let d { p.onData = { [weak self] bytes, n in d.drain(); self?.take(bytes, n); d.heard(bytes, n) } } else { p.onData = { [weak self] bytes, n in self?.take(bytes, n) } }
        p.onEnd = { [weak self] code in
            let left = d?.finish(code)
            DispatchQueue.main.async {
                guard let self, self.pty === p else { return }
                self.pty = nil; self.ended = code; self.dial = nil
                // ssh's own failures are 255; any other number is what the last command on the server left.
                let lost = self.launch.isServer && left == nil && (code == 255 || p.wasKilled)
                self.link = lost ? TermLink(state: .lost, since: self.link?.since ?? 0, cut: self.link?.cut ?? false, unsure: self.link?.unsure ?? false) : nil
                self.dropped = self.dropped || self.isHolding; self.held = []
                self.connect = left
                if left?.spoke == true { self.hasSpoken = true }
                self.with { $0.tidyAfterExit() }
                self.onChange(); self.onOutput()
            }
        }
        if let d, let key = TermPassKey(kind) {
            let w = TermPass(key, queue)
            w.onNews = { [weak self] n in if let self, self.pty === p { self.onNews(n) } }
            w.onTyped = { [weak self] b, said in if let self, self.pty === p { self.onTyped(b, said) } }
            w.onPhrase = { [weak self] b, f in if let self, self.pty === p { self.onPhrase(b, f) } }
            pass = w
            d.answer(with: w, on: p)
        }
        pty = p
        d?.mind(p)
        d?.start()
        p.start()
        return true
    }
    /// Gives a connection up that is still on its way. The screen stays, to try again.
    func stop() { guard isConnecting else { return }; dial?.stop(); pty?.close() }
    /// From the beginning, whether it is still on its way or over.
    @discardableResult
    func again() -> Bool {
        if isConnecting || link != nil { pty?.close(); pty = nil; dial = nil }
        return start()
    }
    /// The network of this Mac has changed, or the Mac has woken up.
    func network(woke: Bool = false) { dial?.network(woke: woke) }
    private func turn(_ l: TermLink?) {
        let was = isLost, keys = held
        link = l
        if l == nil {
            held = []; dropped = false
            keys.forEach(put)
            if was { onBack() }
        } else if isLost, !keys.isEmpty { held = []; dropped = true }
        onChange()
    }

    private func take(_ bytes: UnsafePointer<UInt8>, _ n: Int) {
        // Small pieces, so a frame never waits long for the lock.
        var i = 0, title = ""
        while i < n {
            let m = min(8192, n - i)
            lock.lock()
            core.feed(bytes + i, m)
            title = core.title
            lock.unlock()
            i += m
        }
        if title != self.title { self.title = title; DispatchQueue.main.async { [weak self] in self?.onChange() } }
        if watched.load(ordering: .relaxed), !told.exchange(true, ordering: .acquiringAndReleasing) {
            DispatchQueue.main.async { [weak self] in self?.onOutput() }
        }
    }

    /// Nobody looks: output is kept, and no one is told about it.
    func watch(_ on: Bool) { watched.store(on, ordering: .relaxed); told.store(false, ordering: .releasing) }
    /// Before a copy is taken: whatever comes from now on is told again.
    func acknowledge() { told.store(false, ordering: .releasing) }

    func with<T>(_ body: (TermCore) -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body(core)
    }

    // MARK: Keys and size

    func send(_ bytes: [UInt8]) { if !bytes.isEmpty, goes(bytes) { put(bytes) } }
    /// Whether it goes to the server now.
    private func goes(_ bytes: [UInt8]) -> Bool {
        guard let link, pty != nil else { return true }
        if link.state == .lost { if !dropped { dropped = true; onChange() }; return false }
        if Self.isUrgent(bytes) { held = []; onChange(); return true }   // Ctrl-C: what was typed before it is not wanted any more
        let first = held.isEmpty
        if held.reduce(0, { $0 + $1.count }) + bytes.count <= 1 << 20 { held.append(bytes) }
        if first { onChange() }
        return false
    }
    private static func isUrgent(_ b: [UInt8]) -> Bool { b.count == 1 && [3, 26, 28].contains(b[0]) }   // Ctrl-C, Ctrl-Z, Ctrl-\
    private func put(_ bytes: [UInt8]) {
        with { $0.watch.pressed(bytes, $0) }
        dial?.typed(bytes)
        pty?.write(bytes, urgent: Self.isUrgent(bytes))
    }
    func send(_ s: String) { send(Array(s.utf8)) }

    /// Pasted text cannot end the paste early or press keys of its own: control characters are taken out.
    static func pasted(_ s: String, bracketed: Bool) -> [UInt8] {
        var out: [UInt8] = []
        let text = s.replacingOccurrences(of: "\r\n", with: "\n")
        for u in text.unicodeScalars {
            switch u.value {
            case 10, 13: out.append(13)
            case 9: out.append(9)
            case 0..<32, 127..<160: break
            default: out += Array(String(u).utf8)
            }
        }
        return bracketed ? Array("\u{1b}[200~".utf8) + out + Array("\u{1b}[201~".utf8) : out
    }
    func paste(_ s: String) {
        send(Self.pasted(s, bracketed: with { $0.bracketedPaste }))
    }

    func resize(cols: Int, rows: Int) {
        var keep: (line: Int, cell: Int)?
        let changed = with { core -> Bool in
            guard core.cols != cols || core.rows != rows else { return false }
            if let anchor { keep = core.history.place(ofRow: anchor) }
            core.resize(cols: cols, rows: rows)
            if let k = keep { anchor = core.history.row(ofLine: k.line, cell: k.cell) }
            return true
        }
        guard changed else { return }
        selection = nil
        pty?.resize(cols: cols, rows: rows)
    }

    /// The command at the prompt that was not run yet.
    var waiting: String? { with { $0.watch.waiting($0) } }

    /// A program other than the shell is in front, or a server's full screen would be lost.
    var busyWith: String? {
        guard let pty, !isLost else { return nil }   // what is lost is not ended by closing it
        if let host = kind.server { return with { $0.isAlternate } ? host : nil }
        return pty.foreground
    }

    func close() { pty?.close(); pty = nil; dial = nil; onOutput = {}; onChange = {}; onBack = {}; onRan = { _ in }; onNews = { _ in }; onTyped = { _, _ in }; onPhrase = { _, _ in } }

    // MARK: Text

    /// The selected text. Rows that are one line come out as one line.
    func text(_ s: TermSelection) -> String {
        with { core in
            let (a, b) = s.ordered
            var out = String.UnicodeScalarView(), wraps = false
            let row = UnsafeMutablePointer<TermCell>.allocate(capacity: core.cols)
            defer { row.deallocate() }
            for r in max(a.row, core.firstRow)...max(b.row, core.firstRow) {
                guard core.read(row: r, into: row, wraps: &wraps) else { continue }
                let from = r == a.row ? a.col : 0, to = r == b.row ? min(b.col, core.cols) : core.cols
                var line: [UInt32] = [], last = 0
                for i in from..<max(from, to) {
                    let c = row[i]
                    if c.flags & (TermFlag.tail | TermFlag.spacer) != 0 { continue }
                    line.append(c.ch)
                    if c.marks != 0 { line += core.marks.list(c.marks) }
                    if c.ch != 32 { last = line.count }
                }
                for c in wraps ? line[...] : line[..<last] { if let u = Unicode.Scalar(c) { out.append(u) } }
                if r < b.row, !wraps { out.append("\n") }
            }
            return String(out)
        }
    }

    /// Everywhere `words` is, oldest first, at most `most` (the newest are kept). The lock is let go between blocks of rows.
    func find(_ words: String, most: Int = 5000) -> [TermSelection] {
        let q = TermFind(words)
        guard !q.isEmpty else { return [] }
        var found: [TermSelection] = []
        var next = with { $0.screenTop + $0.rows } - 1
        while true {
            let more = with { core -> Bool in
                var wraps = false
                let row = UnsafeMutablePointer<TermCell>.allocate(capacity: core.cols)
                defer { row.deallocate() }
                var done = 0
                while done < 512 {
                    guard next >= core.firstRow, found.count < most else { return false }
                    // Up to the start of the line this row is part of.
                    var first = next
                    while first > core.firstRow, core.read(row: first - 1, into: row, wraps: &wraps), wraps { first -= 1 }
                    var line = TermFind.Line()
                    for r in first...next { _ = core.read(row: r, into: row, wraps: &wraps); line.add(row, core.cols, r) }
                    found += q.matches(line).reversed()
                    done += next - first + 1
                    next = first - 1
                }
                return true
            }
            if !more { break }
        }
        return found.prefix(most).reversed()
    }
}

/// A place between two cells, by row number.
struct TermSpot: Equatable, Comparable {
    var row: Int, col: Int
    static func < (a: TermSpot, b: TermSpot) -> Bool { (a.row, a.col) < (b.row, b.col) }
}
struct TermSelection: Equatable {
    var from: TermSpot, to: TermSpot
    var ordered: (TermSpot, TermSpot) { from <= to ? (from, to) : (to, from) }
    /// Columns of this row inside it.
    func columns(row: Int, cols: Int) -> Range<Int>? {
        let (a, b) = ordered
        guard row >= a.row, row <= b.row else { return nil }
        let x = row == a.row ? a.col : 0, z = row == b.row ? min(b.col, cols) : cols
        return x < z ? x..<z : nil
    }
}

/// Looks for words regardless of case, and of accents when none were typed: `loi` finds `lỗi`, `lỗi` does not find `loi`.
struct TermFind {
    private let words: [UInt32], plain: Bool
    var isEmpty: Bool { words.isEmpty }

    init(_ s: String) {
        let u = s.precomposedStringWithCanonicalMapping.unicodeScalars.map(\.value).prefix(200)
        plain = u.allSatisfy { $0 < 128 }
        words = u.map { [plain] in TermFind.fold($0, plain) }
    }

    /// A line's cells one after another, with where each one is.
    struct Line {
        var cells: [UInt32] = [], at: [TermSpot] = [], ends: [Int] = []
        mutating func add(_ row: UnsafePointer<TermCell>, _ cols: Int, _ r: Int) {
            for i in 0..<cols where row[i].flags & (TermFlag.tail | TermFlag.spacer) == 0 { 
                cells.append(row[i].ch); at.append(TermSpot(row: r, col: i))
                ends.append(i + (row[i].flags & TermFlag.wide != 0 ? 2 : 1))
            }
        }
    }

    func matches(_ l: Line) -> [TermSelection] {
        guard !words.isEmpty, l.cells.count >= words.count else { return [] }
        let text = l.cells.map { TermFind.fold($0, plain) }, n = words.count
        var out: [TermSelection] = [], i = 0
        while i + n <= text.count {
            var k = 0
            while k < n, text[i + k] == words[k] { k += 1 }
            if k == n {
                out.append(TermSelection(from: l.at[i], to: TermSpot(row: l.at[i + n - 1].row, col: l.ends[i + n - 1])))
                i += n
            } else { i += 1 }
        }
        return out
    }

    private static let folded = OSAllocatedUnfairLock(initialState: [UInt32: UInt32]())
    static func fold(_ c: UInt32, _ plain: Bool) -> UInt32 {
        if c < 128 { return c &- 65 < 26 ? c + 32 : c }
        return folded.withLock { known in
            let key = plain ? c | 1 << 31 : c
            if let k = known[key] { return k }
            var to = c
            if let u = Unicode.Scalar(c) {
                var s = String(u).lowercased()
                if plain { s = s == "đ" ? "d" : s.folding(options: .diacriticInsensitive, locale: nil) }
                if s.unicodeScalars.count == 1, let f = s.unicodeScalars.first { to = f.value }
            }
            if known.count > 8192 { known.removeAll() }
            known[key] = to
            return to
        }
    }
}
