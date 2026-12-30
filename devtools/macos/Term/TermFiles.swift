import Darwin
import Foundation
import Synchronization

/// Files of this Mac, as the page of files needs them.
enum LocalFiles {
    static func list(_ path: String) throws -> [FileItem] {
        guard let d = opendir(path) else { throw trouble(errno) }
        defer { closedir(d) }
        var all: [FileItem] = []
        while let e = readdir(d) {
            let name = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) } }
            guard name != ".", name != ".." else { continue }
            if let i = look(path + "/" + name) { all.append(i) }
            if all.count > SftpLink.mostItems { throw FileTrouble.tooMany }
        }
        return all
    }
    /// The thing itself; for a link, whether it leads to a folder.
    static func look(_ path: String) -> FileItem? {
        var s = stat()
        guard lstat(path, &s) == 0 else { return nil }
        let link = s.st_mode & S_IFMT == S_IFLNK
        if link { var t = stat(); if stat(path, &t) == 0 { s = t } }
        return FileItem(name: (path as NSString).lastPathComponent, isFolder: s.st_mode & S_IFMT == S_IFDIR, isLink: link, size: UInt64(max(0, s.st_size)),
                        modified: Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec)), mode: UInt32(s.st_mode & 0o7777))
    }
    static func makeFolder(_ path: String) throws { if mkdir(path, 0o755) != 0 { throw trouble(errno) } }
    static func rename(_ a: String, _ b: String, over: Bool = false) throws {
        if over ? Darwin.rename(a, b) != 0 : renamex_np(a, b, UInt32(RENAME_EXCL)) != 0 { throw trouble(errno) }
    }
    static func trouble(_ e: Int32) -> FileTrouble {
        switch e { case ENOENT: .missing; case EACCES, EPERM: .forbidden; case EEXIST, ENOTEMPTY: .exists; default: .disk(e) }
    }
}

/// Copies files and folders between this Mac and a server, on a background queue. What it has done so far can be read at
/// any time. Each file is written under another name and takes its own only when it is whole.
final class FileCopy {
    enum Way { case up, down }
    struct State: Equatable {
        var bytes: UInt64 = 0, all: UInt64 = 0, files = 0, allFiles = 0, name = ""
        /// Counting what there is, before the first byte.
        var counting = true, finished = false
        /// Not copied: links inside folders and odd files, and those that failed with the first reason.
        var skipped = 0, failed = 0, why: FileTrouble?
        /// Bytes a second of late, and seconds to go; nil until there is something to go by.
        var speed = 0.0, left: Double?
    }
    let way: Way, to: String, names: [(old: String, new: String)]
    private var link: SftpLink!
    private let from: String, over: Bool
    private let state = Mutex(State()), stopping = Atomic<Bool>(false)
    private var mark = (time: 0.0, bytes: UInt64(0)), began = 0.0, job: [Step] = [], depth = 0
    static let mostFiles = 200_000, mostDepth = 60

    private struct Step { var from: String, to: String, item: FileItem }

    /// `over`: a file that is there already gives way; folders are filled up. Without it nothing there is touched.
    init(_ way: Way, from: String, to: String, names: [(old: String, new: String)], over: Bool) {
        self.way = way; self.from = from; self.to = to; self.names = names; self.over = over
    }
    var now: State { state.withLock { $0 } }
    /// Stops after the piece under way; the unfinished file goes.
    func stop() { stopping.store(true, ordering: .releasing) }
    private var stopped: Bool { stopping.load(ordering: .acquiring) }

    /// It could not even begin.
    func fail(_ e: FileTrouble) { note(e); state.withLock { $0.finished = true; $0.counting = false } }
    /// Returns when all is done, stopped or lost.
    func run(_ link: SftpLink) {
        self.link = link
        began = Self.clock()
        do {
            for n in names {
                guard FileItem.isName(n.old), FileItem.isName(n.new) else { note(FileTrouble.garbled); continue }
                try count(SftpLink.join(from, n.old), SftpLink.join(to, n.new), top: true)
            }
            state.withLock { $0.counting = false }
            began = Self.clock(); mark = (began, 0)
            for s in job {
                if stopped { throw FileTrouble.stopped }
                state.withLock { $0.name = s.item.name }
                do { try step(s) } catch let e as FileTrouble {
                    switch e { case .stopped, .gone, .silent, .garbled: throw e; case .disk(ENOSPC), .disk(EDQUOT): throw e; default: note(e) }
                }
                if !s.item.isFolder { state.withLock { $0.files += 1 } }
            }
        } catch { note(error as? FileTrouble ?? .garbled) }
        state.withLock { $0.finished = true; $0.counting = false; $0.left = nil }
    }
    private func note(_ e: FileTrouble) { state.withLock { $0.failed += 1; if $0.why == nil || e == .stopped { $0.why = e } } }
    private static func clock() -> Double { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 }

    // MARK: What there is

    private func count(_ a: String, _ b: String, top: Bool) throws {
        if stopped { throw FileTrouble.stopped }
        guard job.count < Self.mostFiles, depth < Self.mostDepth else { throw FileTrouble.tooMany }
        var i: FileItem
        if way == .down { i = try link.look(a) } else { guard let l = LocalFiles.look(a) else { return note(.missing) }; i = l }
        if i.isLink {
            // One the person picked is followed when it is a file; those inside a folder could lead anywhere.
            guard top else { state.withLock { $0.skipped += 1 }; return }
            if way == .down { i = try link.look(a, follow: true) }
            if i.isFolder { state.withLock { $0.skipped += 1 }; return }
        }
        try add(i, a, b)
    }
    private func add(_ i: FileItem, _ a: String, _ b: String) throws {
        job.append(Step(from: a, to: b, item: i))
        guard i.isFolder else { return state.withLock { $0.allFiles += 1; $0.all += i.size } }
        depth += 1; defer { depth -= 1 }
        guard depth < Self.mostDepth else { throw FileTrouble.tooMany }
        let inside: [FileItem]
        do { inside = way == .down ? try link.list(a) : try LocalFiles.list(a) } catch let e as FileTrouble where e == .forbidden || e == .missing { return note(e) }
        for k in inside {
            if stopped { throw FileTrouble.stopped }
            guard job.count < Self.mostFiles else { throw FileTrouble.tooMany }
            guard k.usable, !k.isLink else { state.withLock { $0.skipped += 1 }; continue }
            try add(k, SftpLink.join(a, k.name), SftpLink.join(b, k.name))
        }
    }

    // MARK: One file

    private func step(_ s: Step) throws { way == .down ? try down(s) : try up(s) }

    private func down(_ s: Step) throws {
        if s.item.isFolder {
            if let there = LocalFiles.look(s.to) { if there.isFolder, !there.isLink { return }; throw FileTrouble.exists }
            return try LocalFiles.makeFolder(s.to)
        }
        if let there = LocalFiles.look(s.to), !over || there.isFolder { throw FileTrouble.exists }
        let part = Self.part(s.to)
        let fd = Darwin.open(part, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw LocalFiles.trouble(errno) }
        var whole = false
        defer { close(fd); if !whole { unlink(part) } }
        let about = try link.read(s.from, into: fd) { moved($0) }
        fchmod(fd, mode_t(about.mode & 0o755 | 0o600))   // never more than this Mac's own files may do
        if let m = about.modified { let t = timespec(tv_sec: Int(m.timeIntervalSince1970), tv_nsec: 0); _ = [t, t].withUnsafeBufferPointer { futimens(fd, $0.baseAddress) } }
        try LocalFiles.rename(part, s.to, over: over)
        whole = true
    }

    private func up(_ s: Step) throws {
        if s.item.isFolder {
            do { let there = try link.look(s.to, follow: true); if there.isFolder { return }; throw FileTrouble.exists } catch FileTrouble.missing {}
            return try link.makeFolder(s.to)
        }
        var to = s.to, mode = s.item.mode & 0o777
        do {
            let there = try link.look(s.to, follow: true)
            if !over || there.isFolder { throw FileTrouble.exists }
            // The file a link leads to is the one that is replaced, and it keeps its permissions.
            to = try link.real(s.to); mode = there.mode & 0o777
        } catch FileTrouble.missing {}
        let fd = Darwin.open(s.from, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw LocalFiles.trouble(errno) }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { state.withLock { $0.skipped += 1 }; return }
        let part = Self.part(to)
        do {
            try link.write(fd, size: UInt64(st.st_size), to: part, mode: mode, modified: UInt32(clamping: st.st_mtimespec.tv_sec)) { moved($0) }
            try link.rename(part, to, over: over)
        } catch { if !link.isDead { try? link.removeFile(part) }; throw error }
    }
    /// Beside the file, hidden, unlike any other.
    static func part(_ path: String) -> String {
        let folder = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        return SftpLink.join(folder, "." + String(name.prefix(40)) + "." + String(UInt32.random(in: .min ... .max), radix: 36) + ".part")
    }

    private func moved(_ n: Int) -> Bool {
        let t = Self.clock()
        state.withLock { s in
            s.bytes += UInt64(n)
            guard t - mark.time >= 0.5 else { return }
            let v = Double(s.bytes - mark.bytes) / (t - mark.time)
            s.speed = s.speed == 0 ? v : s.speed * 0.7 + v * 0.3
            mark = (t, s.bytes)
            if t - began > 1, s.speed > 0 { s.left = Double(s.all > s.bytes ? s.all - s.bytes : 0) / s.speed }
        }
        return !stopped
    }

    /// "ghi chú 2.txt" when there is one already.
    static func free(_ name: String, among taken: Set<String>) -> String {
        let low = Set(taken.map { $0.lowercased() })
        guard low.contains(name.lowercased()) else { return name }
        let ext = (name as NSString).pathExtension, base = name.hasPrefix(".") && !name.dropFirst().contains(".") ? name : (name as NSString).deletingPathExtension
        for i in 2..<10_000 { let n = base + " \(i)" + (ext.isEmpty || base == name ? "" : "." + ext); if !low.contains(n.lowercased()) { return n } }
        return name + " " + UUID().uuidString.prefix(8)
    }
}

/// One connection and the queue it is used from. It is made when it is first needed, and again after it was lost.
final class SftpLine {
    let queue: DispatchQueue
    var onStep: ((TermConnect) -> Void)?
    private let launch: TermLaunch, held = Mutex<SftpLink?>(nil), closed = Atomic<Bool>(false)
    private let key: TermPassKey?
    init(_ launch: TermLaunch, _ name: String, key: TermPassKey? = nil) { self.launch = launch; self.key = key; queue = DispatchQueue(label: name, qos: .userInitiated) }

    /// On `queue`.
    func use<T>(_ body: (SftpLink) throws -> T) throws -> T {
        if closed.load(ordering: .acquiring) { throw FileTrouble.stopped }
        let l: SftpLink
        if let old = held.withLock({ $0 }), !old.isDead { l = old } else {
            l = SftpLink(launch, key: key); l.onStep = onStep
            held.withLock { $0 = l }   // first, so that it can be stopped while it still connects
            do { try l.open() } catch { drop(); throw error }
        }
        do { return try body(l) } catch let e as FileTrouble {
            switch e { case .gone, .silent, .garbled, .stopped: if e != .stopped || l.isDead { drop() }; default: break }
            throw e
        }
    }
    func drop() { held.withLock { $0?.stop(); $0 = nil } }
    func close() { closed.store(true, ordering: .releasing); drop() }
}

/// Removes a file, or a folder with all that is in it. Links are removed, never followed.
func sftpRemove(_ path: String, _ l: SftpLink, depth: Int = 0) throws {
    let i = try l.look(path)
    guard i.isFolder else { return try l.removeFile(path) }
    guard depth < FileCopy.mostDepth else { throw FileTrouble.tooMany }
    for k in try l.list(path) {
        guard k.usable else { throw FileTrouble.refused(FileItem.readable(k.name)) }
        try sftpRemove(SftpLink.join(path, k.name), l, depth: depth + 1)
    }
    try l.removeFolder(path)
}
