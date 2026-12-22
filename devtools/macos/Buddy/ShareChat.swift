import Foundation

// Messages between buddies, kept on this Mac only: one conversation per other Mac (by its key, not its name), each
// message for seven days, then gone. No AppKit, so the tests can use it. BuddyMessages shows it.

/// One line of a conversation: words, or a file that went one way or the other.
struct ShareNote: Codable, Equatable, Identifiable, Sendable {
    /// queued: the Mac could not be reached, tried again by itself until it can (seven days at most).
    /// held: it reached a LAN Mac that has not yet let this one write; shown there once its person says yes.
    enum State: String, Codable, Sendable { case sending, sent, failed, received, queued, held }
    /// Neither words nor a file: a ping, a call that was talked on (`secs` long), one that was not, one you turned down.
    enum Event: String, Codable, Sendable { case ping, call, missed, declined }
    var id = UUID()
    /// Said from this Mac.
    var mine: Bool
    var at: Date
    var text: String? = nil
    var file: String? = nil, size: Int64? = nil
    var event: Event? = nil, secs: Double? = nil
    var state: State
    /// Why it did not go, in words.
    var why: String? = nil
    /// The one reaction on it, put by the other side (yours on their message, theirs on yours).
    var react: String? = nil
}

/// The other Mac of a conversation, as it was last seen, and what was said.
struct ShareThread: Codable, Equatable, Identifiable, Sendable {
    /// Its key's id: the same Mac however it names itself.
    var id: String
    var name: String
    /// For your own Macs: the name Tailscale has for it, which it can't choose.
    var device: String? = nil
    var trust: String = ShareTrust.stranger.rawValue
    var route = "LAN", host = ""
    var notes: [ShareNote] = []
    var unread = 0

    var shown: String { device ?? name }
    var trusted: ShareTrust { ShareTrust(rawValue: trust) ?? .stranger }
    var last: Date { notes.last?.at ?? .distantPast }
}

struct ShareChatLog: Codable, Equatable, Sendable {
    static let keep: TimeInterval = 7 * 86_400
    static let mostNotes = 500, mostThreads = 50

    var threads: [ShareThread] = []
    /// LAN Macs you let write to you: id → the name it had then. Your own Macs need no leave.
    var allowed: [String: String] = [:]
    /// LAN Macs that wrote before you let them: their messages wait here for your yes, not shown as conversations.
    var requests: [ShareThread] = []
    static let mostRequests = 10, mostHeld = 20

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        threads = try c.decodeIfPresent([ShareThread].self, forKey: .threads) ?? []
        allowed = try c.decodeIfPresent([String: String].self, forKey: .allowed) ?? [:]
        requests = try c.decodeIfPresent([ShareThread].self, forKey: .requests) ?? []
    }

    func thread(_ id: String) -> ShareThread? { threads.first { $0.id == id } }

    /// The conversation with `p`, made if new; its name, address and trust brought up to date.
    @discardableResult mutating func meet(_ p: SharePeer) -> Int {
        if let i = threads.firstIndex(where: { $0.id == p.id }) {
            threads[i].name = p.name
            if let d = p.device { threads[i].device = d }
            threads[i].trust = p.trust.rawValue; threads[i].route = p.route
            if !p.host.isEmpty { threads[i].host = p.host }
            return i
        }
        threads.append(ShareThread(id: p.id, name: p.name, device: p.device, trust: p.trust.rawValue, route: p.route, host: p.host))
        return threads.count - 1
    }

    mutating func add(_ n: ShareNote, with p: SharePeer, unread: Bool = false) {
        let i = meet(p)
        threads[i].notes.append(n)
        if threads[i].notes.count > Self.mostNotes { threads[i].notes.removeFirst(threads[i].notes.count - Self.mostNotes) }
        if unread { threads[i].unread += 1 }
    }

    /// Whether the conversation already has this message (one sent twice is kept once).
    func has(_ note: UUID, in thread: String) -> Bool {
        (self.thread(thread)?.notes.contains { $0.id == note } ?? false) || (requests.first { $0.id == thread }?.notes.contains { $0.id == note } ?? false)
    }

    /// A message from a Mac not yet let in: kept for your yes. False when there is no room (too many Macs or messages).
    mutating func hold(_ n: ShareNote, from p: SharePeer) -> Bool {
        if let i = requests.firstIndex(where: { $0.id == p.id }) {
            guard requests[i].notes.count < Self.mostHeld else { return false }
            requests[i].name = p.name; requests[i].host = p.host
            requests[i].notes.append(n); requests[i].unread += 1
            return true
        }
        guard requests.count < Self.mostRequests else { return false }
        requests.append(ShareThread(id: p.id, name: p.name, device: p.device, trust: p.trust.rawValue, route: p.route, host: p.host, notes: [n], unread: 1))
        return true
    }

    /// You let it write: what it said waits in its conversation, unread.
    mutating func admit(_ id: String) {
        guard let i = requests.firstIndex(where: { $0.id == id }) else { return }
        let r = requests.remove(at: i)
        allowed[r.id] = r.name
        let p = SharePeer(id: r.id, name: r.name, trust: r.trusted, route: r.route, host: r.host, device: r.device)
        for n in r.notes { add(n, with: p, unread: true) }
    }

    mutating func drop(_ id: String) { requests.removeAll { $0.id == id } }

    /// The other side reacted to `note` (empty takes it back). False when there is no such message.
    @discardableResult mutating func react(_ note: UUID, in thread: String, _ emoji: String) -> Bool {
        guard let i = threads.firstIndex(where: { $0.id == thread }), let j = threads[i].notes.firstIndex(where: { $0.id == note }) else { return false }
        threads[i].notes[j].react = emoji.isEmpty ? nil : emoji
        return true
    }

    /// Messages waiting to go, oldest first, with their conversation.
    var queued: [(thread: String, note: ShareNote)] {
        threads.flatMap { t in t.notes.filter { $0.state == .queued && $0.text != nil }.map { (t.id, $0) } }.sorted { $0.note.at < $1.note.at }
    }

    mutating func update(_ note: UUID, in thread: String, _ change: (inout ShareNote) -> Void) {
        guard let i = threads.firstIndex(where: { $0.id == thread }), let j = threads[i].notes.firstIndex(where: { $0.id == note }) else { return }
        change(&threads[i].notes[j])
    }

    mutating func read(_ thread: String) {
        if let i = threads.firstIndex(where: { $0.id == thread }) { threads[i].unread = 0 }
    }

    var unread: Int { threads.reduce(0) { $0 + $1.unread } }

    /// Older than seven days goes; a conversation with nothing left goes with it. Newest first, at most 50.
    mutating func prune(now: Date = Date()) {
        for i in threads.indices {
            threads[i].notes.removeAll { now.timeIntervalSince($0.at) > Self.keep }
            threads[i].unread = min(threads[i].unread, threads[i].notes.filter { !$0.mine }.count)
        }
        threads.removeAll { $0.notes.isEmpty }
        for i in requests.indices { requests[i].notes.removeAll { now.timeIntervalSince($0.at) > Self.keep } }
        requests.removeAll { $0.notes.isEmpty }
        threads.sort { $0.last > $1.last }
        if threads.count > Self.mostThreads { threads.removeLast(threads.count - Self.mostThreads) }
        if allowed.count > 200 { allowed = Dictionary(uniqueKeysWithValues: allowed.prefix(200).map { ($0.key, $0.value) }) }
    }

    mutating func forget(_ thread: String) { threads.removeAll { $0.id == thread } }

    /// Bytes the history takes on disk, as last saved.
    static func size(_ url: URL = place) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: On disk

    static var place: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Dev Tools/buddy-messages.json")
    }

    static func load(_ url: URL = place) -> ShareChatLog {
        guard let d = try? Data(contentsOf: url), var log = try? JSONDecoder().decode(ShareChatLog.self, from: d) else { return ShareChatLog() }
        log.threads.removeAll { ShareTalk.validID($0.id) == nil }
        log.requests.removeAll { ShareTalk.validID($0.id) == nil }
        log.prune()
        return log
    }

    /// Readable by this user only.
    func save(_ url: URL = place) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// How many messages a Mac may send in a minute, and who was told no a moment ago (asked again only after ten minutes).
struct ShareChatGate: Sendable {
    static let perMinute = 30, quiet: TimeInterval = 600
    private var said: [String: [Double]] = [:], refused: [String: Double] = [:]

    /// Counts one message from `id`; false when it has said too much this minute.
    mutating func take(_ id: String, now: Double) -> Bool {
        var times = (said[id] ?? []).filter { now - $0 < 60 }
        guard times.count < Self.perMinute else { said[id] = times; return false }
        times.append(now); said[id] = times
        if said.count > 500 { said = said.filter { !$0.value.isEmpty && now - ($0.value.last ?? 0) < 60 } }
        return true
    }
    mutating func refuse(_ id: String, now: Double) { refused[id] = now }
    func shut(_ id: String, now: Double) -> Bool { refused[id].map { now - $0 < Self.quiet } ?? false }
}
