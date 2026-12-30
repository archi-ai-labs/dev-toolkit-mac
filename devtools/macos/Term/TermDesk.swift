import AppKit

/// What a page of files is about: this Mac on the left, a server on the right, and the copies under way between them. It
/// stays while its tab does; the view only shows it.
@MainActor
final class FileDesk {
    enum Side: Int { case mac, server; var other: Side { self == .mac ? .server : .mac } }
    enum Sort { case name, date, size }
    struct Column {
        var path = "", all: [FileItem] = [], shown: [FileItem] = []
        var busy = false, trouble: FileTrouble?
        var back: [String] = [], filter = "", sort = Sort.name, down = false
        /// Names, so a new list keeps them.
        var picked = Set<String>()
        fileprivate var ticket = 0
    }
    let kind: TermSession.Kind
    private(set) var columns = [Column(), Column()]
    subscript(_ s: Side) -> Column { get { columns[s.rawValue] } set { columns[s.rawValue] = newValue } }
    var name: String { kind.server ?? "" }
    var onChange: (Side) -> Void = { _ in }
    private let look: SftpLine, carry: SftpLine
    private(set) var copies: [FileCopy] = []
    /// The connection to the server while it is being made.
    private(set) var way: TermConnect?
    /// Hidden files too, in both columns.
    var showsHidden = UserDefaults.standard.bool(forKey: "terminalHiddenFiles") {
        didSet { UserDefaults.standard.set(showsHidden, forKey: "terminalHiddenFiles"); for s in [Side.mac, .server] { sift(s); onChange(s) } }
    }

    init?(_ kind: TermSession.Kind, ssh: String, home: String = NSHomeDirectory()) {
        guard let l = SftpLink.launch(kind, ssh: ssh) else { return nil }
        self.kind = kind
        let key = TermPassKey(kind)
        look = SftpLine(l, "term.files", key: key); carry = SftpLine(l, "term.copy", key: key)
        look.onStep = { [weak self] c in DispatchQueue.main.async { MainActor.assumeIsolated { if let self, self[.server].busy { self.way = c; self.onChange(.server) } } } }
        go(.mac, home); go(.server, "")
    }
    func close() { copies.forEach { $0.stop() }; look.close(); carry.close(); onChange = { _ in } }
    var isCopying: Bool { copies.contains { !$0.now.finished } }

    // MARK: Looking round

    func go(_ s: Side, _ path: String, back: Bool = true) {
        let old = self[s].path
        self[s].ticket += 1; self[s].busy = true; self[s].trouble = nil
        onChange(s)
        let mine = self[s].ticket
        ask(s) { l in
            let p = try l.map { try $0.real(path.isEmpty ? "." : path) } ?? path
            return (p, try l.map { try $0.list(p) } ?? LocalFiles.list(p))
        } then: { [weak self] (r: Result<(String, [FileItem]), Error>) in
            guard let self, self[s].ticket == mine else { return }
            self[s].busy = false; if s == .server { self.way = nil }
            switch r {
            case .success(let (p, all)):
                if p != old {
                    if back, !old.isEmpty { self[s].back.append(old); if self[s].back.count > 100 { self[s].back.removeFirst() } }
                    self[s].picked = []; self[s].filter = ""
                }
                self[s].path = p; self[s].all = all
                self.sift(s)
            case .failure(let e): self[s].trouble = e as? FileTrouble ?? .garbled
            }
            self.onChange(s)
        }
    }
    func again(_ s: Side) { go(s, self[s].path, back: false) }
    func up(_ s: Side) { let p = self[s].path; if p != "/", !p.isEmpty { go(s, (p as NSString).deletingLastPathComponent) } }
    func goBack(_ s: Side) { if let p = self[s].back.popLast() { go(s, p, back: false) } }
    func open(_ s: Side, _ i: FileItem) { if i.isFolder, i.usable { go(s, SftpLink.join(self[s].path, i.name)) } }
    func filter(_ s: Side, _ words: String) { self[s].filter = words; sift(s); onChange(s) }
    func sort(_ s: Side, _ by: Sort) {
        if self[s].sort == by { self[s].down.toggle() } else { self[s].sort = by; self[s].down = by != .name }
        sift(s); onChange(s)
    }
    /// Folders first, whichever way the rest goes.
    private func sift(_ s: Side) {
        let c = self[s], words = c.filter.trimmingCharacters(in: .whitespaces)
        let list = c.all.filter { (showsHidden || !$0.name.hasPrefix(".")) && (words.isEmpty || $0.name.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil) }
        self[s].shown = list.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            let same = a.name.localizedStandardCompare(b.name)
            switch c.sort {
            case .name: return c.down ? same == .orderedDescending : same == .orderedAscending
            case .date: if a.modified != b.modified { return ((a.modified ?? .distantPast) < (b.modified ?? .distantPast)) != c.down }
            case .size: if a.size != b.size { return (a.size < b.size) != c.down }
            }
            return same == .orderedAscending
        }
        self[s].picked.formIntersection(self[s].shown.map(\.name))
    }

    /// Off the main thread; `body` gets the connection for the server's side, nil for this Mac.
    private func ask<T>(_ s: Side, _ body: @escaping (SftpLink?) throws -> T, then: @escaping (Result<T, Error>) -> Void) {
        let line = look
        (s == .mac ? DispatchQueue.global(qos: .userInitiated) : line.queue).async {
            let r = Result { s == .mac ? try body(nil) : try line.use { try body($0) } }
            DispatchQueue.main.async { then(r) }
        }
    }

    // MARK: Changing things

    /// Does it, then looks again. `then` gets what went wrong.
    private func change(_ s: Side, _ body: @escaping (SftpLink?) throws -> Void, then: @escaping (FileTrouble?) -> Void) {
        self[s].busy = true; onChange(s)
        ask(s, body) { [weak self] r in
            guard let self else { return }
            var wrong: FileTrouble?
            if case .failure(let e) = r { wrong = e as? FileTrouble ?? .garbled }
            self.again(s)
            then(wrong)
        }
    }
    func makeFolder(_ s: Side, _ name: String, then: @escaping (FileTrouble?) -> Void) {
        let p = SftpLink.join(self[s].path, name)
        self[s].picked = [name]
        change(s, { l in
            if let l { if (try? l.look(p)) != nil { throw FileTrouble.exists }; try l.makeFolder(p) } else { try LocalFiles.makeFolder(p) }
        }, then: then)
    }
    func rename(_ s: Side, _ old: String, _ new: String, then: @escaping (FileTrouble?) -> Void) {
        let a = SftpLink.join(self[s].path, old), b = SftpLink.join(self[s].path, new)
        change(s, { l in if let l { try l.rename(a, b) } else { try LocalFiles.rename(a, b) } }, then: { [weak self] w in if w == nil { self?[s].picked = [new] }; then(w) })
    }
    /// On this Mac into the Trash; on a server for good.
    func remove(_ s: Side, _ names: [String], then: @escaping (FileTrouble?) -> Void) {
        let paths = names.map { SftpLink.join(self[s].path, $0) }
        change(s, { l in
            for p in paths {
                if let l { try sftpRemove(p, l) } else { do { try FileManager.default.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: nil) } catch { throw FileTrouble.refused(error.localizedDescription) } }
            }
        }, then: then)
    }

    // MARK: Copying

    /// Which of these are there already.
    func taken(_ names: [String], on s: Side, in folder: String, then: @escaping (Result<Set<String>, Error>) -> Void) {
        ask(s, { l in Set(try l.map { try $0.list(folder) }?.map(\.name) ?? LocalFiles.list(folder).map(\.name)) }, then: then)
    }
    func copy(to s: Side, from folder: String, names: [(old: String, new: String)], into: String, over: Bool) {
        let c = FileCopy(s == .server ? .up : .down, from: folder, to: into, names: names, over: over), line = carry
        copies.append(c)
        onChange(s)
        line.queue.async { [weak self] in
            do {
                try line.use { l in
                    c.run(l)
                    if let w = c.now.why, [.silent, .garbled].contains(w) || l.isDead { l.stop() }
                }
            } catch { c.fail(error as? FileTrouble ?? .garbled) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.landed(c, s) } }
        }
    }
    private func landed(_ c: FileCopy, _ s: Side) {
        if c.to == self[s].path { self[s].picked = Set(c.names.map(\.new)); again(s) } else { onChange(s) }
        // Nothing went wrong: it is said for a moment, then goes.
        if c.now.failed == 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.forget(c) } }
    }
    func forget(_ c: FileCopy) {
        guard c.now.finished else { return c.stop() }
        copies.removeAll { $0 === c }
        onChange(c.way == .up ? .server : .mac)
    }
    /// The one to show in this column: under way first, then what is waiting, then what is over.
    func copying(to s: Side) -> (now: FileCopy, waiting: Int)? {
        let mine = copies.filter { ($0.way == .up) == (s == .server) }
        guard let c = mine.first(where: { !$0.now.finished }) ?? mine.last else { return nil }
        return (c, mine.filter { !$0.now.finished && $0 !== c }.count)
    }

    // MARK: Words

    static func words(_ e: FileTrouble) -> String {
        switch e {
        case .gone(let w):
            if w.localizedCaseInsensitiveContains("host key") || w.localizedCaseInsensitiveContains("authenticity") { return L("This server is not known to this Mac yet. Open it in a terminal once to check and accept it.", "Máy này chưa biết server đó. Hãy mở bằng terminal một lần để kiểm tra và xác nhận.") }
            if w.localizedCaseInsensitiveContains("permission denied") { return L("The server asks for a password or another key. Open a terminal and let it remember the password, or choose a key file.", "Server đòi mật khẩu hoặc key khác. Hãy mở terminal rồi chọn nhớ mật khẩu, hoặc chọn một file key.") }
            let why = TermFault(w.components(separatedBy: " · "), through: true, changed: false)
            if why != .other, why != .closed { return [why.words, why.advice].filter { !$0.isEmpty }.joined(separator: " ") }
            return w.isEmpty ? L("The connection was lost.", "Mất kết nối.") : L("Could not connect.", "Không kết nối được.")
        case .silent: return L("The server does not answer.", "Server không trả lời.")
        case .stopped: return L("Stopped.", "Đã dừng.")
        case .garbled: return L("The server's answer made no sense.", "Server trả lời sai định dạng.")
        case .missing: return L("It is not there any more.", "Không còn ở đó nữa.")
        case .forbidden: return L("No permission.", "Không có quyền.")
        case .exists: return L("There is one by that name already.", "Đã có mục trùng tên.")
        case .tooMany: return L("Too many files at once.", "Quá nhiều file một lúc.")
        case .changed: return L("The file changed while it was copied.", "File bị thay đổi trong lúc chép.")
        case .disk(let e): return e == ENOSPC ? L("The disk is full.", "Ổ đĩa đã đầy.") : L("The disk said: \(String(cString: strerror(e))).", "Ổ đĩa báo lỗi: \(String(cString: strerror(e))).")
        case .refused(let s): return s.isEmpty ? L("The server refused.", "Server từ chối.") : L("Refused: \(s)", "Bị từ chối: \(s)")
        }
    }
    private static let bytes: ByteCountFormatter = { let f = ByteCountFormatter(); f.countStyle = .file; f.allowsNonnumericFormatting = false; return f }()
    static func size(_ n: UInt64) -> String { bytes.string(fromByteCount: Int64(min(n, UInt64(Int64.max)))) }
    /// "1 min 20 s": coarse, so it does not flicker.
    static func time(_ s: Double) -> String {
        if s < 60 { let n = max(1, Int(s < 10 ? s.rounded(.up) : (s / 5).rounded(.up) * 5)); return L("\(n) s", "\(n) giây") }
        if s < 3600 { let m = Int(s) / 60, r = Int(s) % 60 / 10 * 10; return r == 0 || m >= 10 ? L("\(m) min", "\(m) phút") : L("\(m) min \(r) s", "\(m) phút \(r) giây") }
        if s < 360_000 { return L("\(Int(s) / 3600) h \(Int(s) % 3600 / 60) min", "\(Int(s) / 3600) giờ \(Int(s) % 3600 / 60) phút") }
        return L("days", "nhiều ngày")
    }
}
