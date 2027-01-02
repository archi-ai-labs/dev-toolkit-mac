import Foundation

// The pair: who the other Mac is, when the two talk, and what Settings › Sync says about it. The rules are SyncBook's,
// the connection ShareTalk's. Nothing here knows what a setting is; that is SyncSource.

/// This Mac's settings, read and written.
@MainActor protocol SyncSource: AnyObject {
    func now() -> SyncNow
    /// Puts them in place, at once. What it cannot take it leaves.
    func apply(_ changes: [String: Data?])
}

/// How the other Mac is reached.
@MainActor protocol SyncRoad: AnyObject {
    var me: String { get }
    func pair(_ m: SyncBook.Mac, _ w: SyncWord) async throws
    func match(_ m: SyncBook.Mac, _ d: Data, take: @escaping @MainActor (Data) -> Data?) async throws
    /// Where that Mac is now, when it does not answer where it was.
    func find(_ id: String) async -> SyncBook.Mac?
}

@MainActor final class SyncPair {
    /// Why the two are not in step, when they are not.
    enum Trouble: String { case away, old, stranger, ended, paused, failed }
    struct Ask { var mac: SyncBook.Mac, leads: Bool, at: Double }

    private let source: SyncSource, file: URL, clock: () -> Double
    /// nil while the buddy is off: it holds the port.
    weak var road: SyncRoad? { didSet { if road != nil { soon(1) } else { onChange() } } }
    private(set) var book: SyncBook?
    /// Asked by this Mac, waiting for a yes; asked by another Mac, waiting for this person.
    private(set) var asking: Ask?, asked: Ask?
    private(set) var trouble: Trouble?, working = false
    /// Why the last request came to nothing.
    private(set) var refused: Trouble?, said: String?
    var onChange: () -> Void = {}
    /// The first exchange is over, told once: the other Mac's name, how many are the same there and here, how many are not.
    var onFirst: (_ name: String, _ same: Int, _ other: Int) -> Void = { _, _, _ in }
    private let asksFor: Double

    private var again = false, fails = 0, next: DispatchWorkItem?, sent: SyncPack?

    init(source: SyncSource, file: URL, asksFor: Double = 600, clock: @escaping () -> Double = { Date().timeIntervalSince1970 }) {
        self.asksFor = asksFor
        self.source = source; self.file = file; self.clock = clock
        book = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(SyncBook.self, from: $0) }.flatMap { $0.version == 1 ? $0 : nil }
    }
    private func save() {
        guard let book else { try? FileManager.default.removeItem(at: file); return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(book).write(to: file, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    // MARK: Making the pair

    /// Asks another Mac. `leads`: start from this Mac's settings.
    func ask(_ m: SyncBook.Mac, leads: Bool) async {
        guard let road else { return }
        let a = Ask(mac: m, leads: leads, at: clock())
        asking = a; asked = nil; refused = nil; expire(a.at); onChange()
        do { try await road.pair(m, leads ? .askMine : .askYours) }
        catch { if asking?.at == a.at { asking = nil; refused = Self.trouble(error); onChange() } }
    }
    /// Nobody answered: the question goes, on both Macs by their own clocks.
    private func expire(_ at: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + asksFor) { [weak self] in MainActor.assumeIsolated {
            guard let self else { return }
            if self.asking?.at == at { self.asking = nil; self.refused = .away; self.onChange() }
            if self.asked?.at == at { self.asked = nil; self.onChange() }
        } }
    }
    func cancelAsk() {
        guard let a = asking else { return }
        asking = nil; onChange()
        Task { try? await road?.pair(a.mac, .no) }
    }
    /// The person's answer to another Mac.
    func answer(_ yes: Bool) async {
        guard let a = asked, let road else { return }
        asked = nil
        guard yes, clock() - a.at < asksFor else { onChange(); try? await road.pair(a.mac, .no); return }
        do { try await road.pair(a.mac, .yes) } catch { refused = Self.trouble(error); onChange(); return }
        begin(a.mac, leads: a.leads)
    }
    private func begin(_ m: SyncBook.Mac, leads: Bool) {
        guard let road else { return }
        book = SyncBook(me: road.me, mac: m, leads: leads, now: source.now(), at: clock())
        asking = nil; asked = nil; refused = nil; trouble = nil; fails = 0
        save(); onChange(); soon(0.5)
    }

    /// A word from another Mac. Only your own Macs and friends come this far; a yes counts only from the Mac that was asked.
    func heard(_ w: SyncWord, from m: SyncBook.Mac) -> Bool {
        let fresh = { (a: Ask?) in a.map { $0.mac.id == m.id && self.clock() - $0.at < self.asksFor } ?? false }
        switch w {
        case .askMine, .askYours:
            // One question at a time; the Mac that asked may ask again.
            if let asked, asked.mac.id != m.id, clock() - asked.at < asksFor { return false }
            asked = Ask(mac: m, leads: w == .askYours, at: clock()); expire(asked!.at); onChange()
            return true
        case .yes:
            guard fresh(asking), let a = asking else { return false }
            begin(m, leads: a.leads)
            return true
        case .no:
            if fresh(asking) { asking = nil; refused = .ended; onChange() }
            if fresh(asked) { asked = nil; onChange() }
            return true
        }
    }

    // MARK: In step

    /// Something may have been edited here.
    func look() {
        guard book != nil else { return }
        let now = source.now(), lost = book!.lost(now)
        if !lost.isEmpty { source.apply(lost); book!.applied(lost.keys, now: source.now()); save() }
        if book!.look(source.now(), at: clock()) { save(); onChange(); if !book!.stopped { soon(0.2) } }
    }
    func soon(_ seconds: Double) {
        guard book != nil else { return }
        next?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { if let self { Task { await self.run() } } } }
        next = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    func run() async {
        guard let b = book, !b.stopped, let road else { return }
        if working { again = true; return }
        working = true; onChange()
        defer { working = false; onChange(); if again { again = false; soon(0.5) } }
        guard road.me == b.me else { trouble = .stranger; return }
        do {
            // The first time it takes a few rounds until nothing is new.
            for _ in 0..<5 {
                try await once(road)
                guard let now = book, now.joining || now.waiting(source.now()) > 0 else { break }
            }
            trouble = nil; fails = 0
            soon(900)   // nothing is missed without it; the page then knows whether the other Mac is there
        } catch {
            trouble = Self.trouble(error); fails += 1
            if trouble == .away, fails % 5 == 1, let m = await road.find(b.mac.id), book?.mac.id == m.id { book?.mac.host = m.host; book?.mac.route = m.route; save() }
            soon([.old, .stranger, .ended].contains(trouble) ? 900 : min(30 * Double(fails), 300))
        }
    }
    /// Asked for on the page: both Macs compare anew. Waits for an exchange that is under way, which may have begun before.
    func check() async {
        for _ in 0..<300 where working { try? await Task.sleep(for: .seconds(0.1)) }
        await run()
    }
    private func once(_ road: SyncRoad) async throws {
        look()
        guard let b = book else { throw ShareError.cancelled }
        let p = b.pack(app: Self.app, now: source.now())
        var q: SyncPack?
        try await road.match(b.mac, p.data()) { [self] d in
            q = absorb(d, from: b.mac.id)
            return q == nil ? nil : book?.marks(source.now()).data()
        }
        if let q, book?.mac.id == b.mac.id { settle(q, q.marks) }
    }
    /// Both Macs have `p`; `marks` is what the other one says it has.
    private func settle(_ p: SyncPack, _ marks: SyncMarks?) {
        guard book != nil else { return }
        let now = source.now()
        book!.settled(p, at: clock())
        if let marks { book!.confirmed(marks, at: clock()) }
        tell(now)
        save()
    }
    /// At once when all is the same. When it is not, the last of it may be on its way: a little later, as it is then.
    private func tell(_ now: SyncNow, late: Bool = false) {
        if let n = book?.news(now, late: late), let b = book { save(); onFirst(b.mac.name, n.same, n.other) }
        guard !late, book?.untold == true else { return }
        let id = book!.mac.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in MainActor.assumeIsolated {
            guard let self, self.book?.mac.id == id else { return }
            self.tell(self.source.now(), late: true)
        } }
    }
    private func absorb(_ d: Data, from id: String) -> SyncPack? {
        guard let p = SyncPack.read(d), book?.mac.id == id else { return nil }
        let now = source.now()
        book!.look(now, at: clock())
        let changes = book!.take(p, now: now, at: clock())
        if !changes.isEmpty { source.apply(changes); book!.applied(changes.keys, now: source.now()) }
        save()
        return p
    }
    static var app: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    private static func trouble(_ e: Error) -> Trouble {
        switch e as? ShareError {
        case .old: .old
        case .refused: .stranger
        case .declined("pair"): .ended
        case .declined("stop"): .paused
        case .declined: .ended
        case .closed, .timeout: .away
        default: .failed
        }
    }

    // MARK: Called by the other Mac

    func may(_ id: String) -> String? { book.map { $0.mac.id != id ? "pair" : $0.stopped ? "stop" : nil } ?? "pair" }
    func take(_ d: Data, from id: String) -> Data? {
        guard may(id) == nil, absorb(d, from: id) != nil, let b = book else { return nil }
        let now = source.now()
        var p = b.pack(app: Self.app, now: now)
        p.marks = b.marks(now)
        sent = p
        return p.data()
    }
    func done(_ d: Data, from id: String) {
        guard book?.mac.id == id, let p = sent else { return }
        sent = nil; settle(p, SyncMarks.read(d))
        trouble = nil; fails = 0; onChange()
    }

    // MARK: From the page

    func set(_ g: SyncGroup, _ on: Bool) {
        guard book != nil else { return }
        if on { book!.groups.insert(g) } else { book!.groups.remove(g) }
        save(); onChange(); soon(0.3)
    }
    /// Each Mac keeps what it has. Edits are still noted, so going on later loses none.
    func stop() { book?.stopped = true; trouble = nil; save(); onChange() }
    func goOn() { book?.stopped = false; save(); onChange(); soon(0.1) }
    func undo(_ id: String) {
        guard let c = book?.undo(id, source.now()) else { return }
        book!.forget(line: id); source.apply(c); look(); onChange()
    }
    /// As before the pair, and the pair is over.
    func undoAll() {
        guard let b = book else { return }
        source.apply(b.undoAll(source.now())); book = nil; trouble = nil; save(); onChange()
    }
    func forget() { book = nil; trouble = nil; save(); onChange() }
    var waiting: Int { book?.waiting(source.now()) ?? 0 }
}
