import Foundation

// Two Macs in step, over the sealed connection of ShareTalk: a word about the pair, and the exchange itself. Who may is
// decided by SyncPair, by the other Mac's key.

/// A word about the pair.
enum SyncWord: String, Sendable {
    /// "Shall we?" and whose settings to start from: the asking Mac's, or the asked one's.
    case askMine = "ask-mine", askYours = "ask-yours"
    case yes, no
}

/// The side that is called. `may`: nil when that Mac may, else why not ("pair": not paired, "stop": stopped here, "busy").
struct SyncDesk: Sendable {
    var may: @Sendable (SharePeer) async -> String? = { _ in "pair" }
    /// Takes in what the other Mac has and answers with all of this one. nil: not to be read.
    var take: @Sendable (Data, SharePeer) async -> Data? = { _, _ in nil }
    /// The other Mac has the answer in place, and says what it has now (SyncMarks).
    var done: @Sendable (Data, SharePeer) async -> Void = { _, _ in }
}

extension ShareTalk {
    private static func push(_ ch: ShareChannel, _ d: Data) async throws {
        var at = d.startIndex
        while at < d.endIndex {
            let end = min(at + ShareWire.chunk, d.endIndex)
            try await ch.push(.data, d[at..<end]); at = end
        }
    }
    private static func pull(_ ch: ShareChannel, _ size: Int64?) async throws -> Data {
        guard let size, size > 0, size <= Int64(SyncPack.most) else { throw ShareError.tooBig }
        var d = Data()
        while d.count < Int(size) {
            let (kind, body) = try await ch.next()
            guard kind == .data, !body.isEmpty, d.count + body.count <= Int(size) else { throw ShareError.garbled }
            d += body
        }
        return d
    }

    /// An older Dev Buddy would only hang up.
    private static func knows(_ ch: ShareChannel) async throws {
        try await ch.say(ShareMsg(t: "ping"))
        guard (try await ch.hear("pong").v ?? 1) >= ShareWire.sync else { throw ShareError.old }
    }

    static func pair(_ ch: ShareChannel, _ w: SyncWord) async throws {
        try await knows(ch)
        try await ch.say(ShareMsg(t: "pair", text: w.rawValue))
        let a = try await ch.hear()
        guard a.t == "ok" else { throw a.t == "no" ? ShareError.declined(a.why ?? "no") : ShareError.garbled }
    }

    /// Calls the other Mac: sends all, hands its answer to `take`, then says what is in place here. `take`: nil when the answer cannot be read.
    static func match(_ ch: ShareChannel, send d: Data, take: (Data) async -> Data?) async throws {
        try await knows(ch)
        try await ch.say(ShareMsg(t: "match", size: Int64(d.count)))
        let go = try await ch.hear()
        guard go.t == "go" else { throw go.t == "no" ? ShareError.declined(go.why ?? "no") : ShareError.garbled }
        try await push(ch, d)
        let back = try await ch.hear("match")
        guard let now = await take(try await pull(ch, back.size)) else { throw ShareError.garbled }
        try await ch.say(ShareMsg(t: "done", size: Int64(now.count)))
        try await push(ch, now)
    }

    static func answer(_ ch: ShareChannel, _ m: ShareMsg, from peer: SharePeer, desk: SyncDesk) async throws {
        guard let size = m.size, size > 0, size <= Int64(SyncPack.most) else { throw ShareError.tooBig }
        if let why = await desk.may(peer) { return try await ch.say(ShareMsg(t: "no", why: why)) }
        try await ch.say(ShareMsg(t: "go"))
        guard let mine = await desk.take(try await pull(ch, size), peer) else { throw ShareError.garbled }
        try await ch.say(ShareMsg(t: "match", size: Int64(mine.count)))
        try await push(ch, mine)
        let end = try await ch.hear("done")
        await desk.done(try await pull(ch, end.size), peer)
    }
}
