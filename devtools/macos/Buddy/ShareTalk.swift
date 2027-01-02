import CryptoKit
import Foundation

// Buddy to buddy: what the two Macs say to each other, over any byte line (a TCP connection in the app, a pipe in the
// tests). No AppKit, no settings: who is who and where files go come in from the caller.

/// Bytes both ways. Reads that wait too long, and a line closed from either end, throw.
protocol ShareLine: AnyObject, Sendable {
    func send(_ d: Data) async throws
    func read(_ n: Int) async throws -> Data
    func close()
}

/// This Mac: its signing key and the name it shows.
struct ShareMe: @unchecked Sendable {
    var key: Curve25519.Signing.PrivateKey, name: String
    var id: String { ShareHello.id(key.publicKey.rawRepresentation) }
}

/// How far the other Mac is trusted. Every file is asked about all the same.
enum ShareTrust: String, Sendable, Equatable {
    /// On Tailscale, signed in to the same account as this Mac.
    case mine
    /// On the LAN; you took a file from this key before.
    case known
    /// On the LAN, never seen.
    case stranger
    /// On the LAN; you marked it a trusted friend. It may write even while the LAN is shut; its files are still asked about.
    case friend
}

/// The other Mac: its id is proven by the greeting; its name is what it calls itself.
struct SharePeer: Sendable, Equatable {
    /// `name` is whatever the other Mac calls itself: anyone can pick any name. `id` comes from its key and can't be faked.
    var id: String, name: String
    var trust = ShareTrust.stranger, route = "LAN"
    /// The address it came from, and for your own Macs the device name Tailscale has for it.
    var host = "", device: String? = nil
}

enum ShareTalk {
    // MARK: Plain frames (before the key)

    static func say(_ line: ShareLine, _ m: ShareMsg) async throws { try await line.send(ShareWire.frame(m.data())) }

    static func frame(_ line: ShareLine, max: Int) async throws -> Data {
        let n = ShareWire.length(try await line.read(4))
        guard n > 0, n <= max else { throw ShareError.tooBig }
        return try await line.read(n)
    }

    static func hear(_ line: ShareLine, _ want: String? = nil) async throws -> ShareMsg {
        guard let m = ShareMsg.read(try await frame(line, max: ShareWire.plainMax)) else { throw ShareError.garbled }
        if let want, m.t != want { throw ShareError.garbled }
        return m
    }

    static func short(_ s: String?, _ most: Int) -> String? {
        guard let s, !s.isEmpty, s.count <= most else { return nil }
        return s
    }
    static let idChars = Set("abcdefghijklmnopqrstuvwxyz0123456789-")
    static func validID(_ s: String?) -> String? {
        guard let s = short(s, 64), s.count >= 16, s.allSatisfy(idChars.contains) else { return nil }
        return s
    }
    static func validName(_ s: String?) -> String {
        let n = ShareName.clean(String((s ?? "").prefix(64)))
        return n == "file" ? "Mac" : n
    }

    // MARK: The greeting

    /// Connects as `me`. `expect`: the id seen when looking for it; another key answering is refused.
    static func helloAsClient(_ line: ShareLine, me: ShareMe, expect: String?) async throws -> (ShareChannel, SharePeer) {
        let eph = Curve25519.KeyAgreement.PrivateKey(), ce = eph.publicKey.rawRepresentation, ck = me.key.publicKey.rawRepresentation
        try await say(line, ShareMsg(t: "hi", name: me.name, k: ce.base64EncodedString(), p: ck.base64EncodedString(), v: ShareWire.version))
        let m = try await hear(line, "hi")
        guard let se = m.bytes, se.count == 32, se != ce, let sk = m.signingKey, sk.count == 32, sk != ck,
              let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: sk), let sig = m.signature,
              let theirs = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: se) else { throw ShareError.garbled }
        let id = ShareHello.id(sk), name = validName(m.name)
        if let expect, expect != id { throw ShareError.refused }
        let t = ShareHello.transcript(clientEph: ce, serverEph: se, clientKey: ck, serverKey: sk, clientName: me.name, serverName: name)
        guard pub.isValidSignature(sig, for: ShareHello.signed(t, role: "s")) else { throw ShareError.refused }
        try await say(line, ShareMsg(t: "auth", sig: try me.key.signature(for: ShareHello.signed(t, role: "c")).base64EncodedString()))
        let key = ShareHello.key(secret: try eph.sharedSecretFromKeyAgreement(with: theirs), transcript: t)
        return (ShareChannel(line, ShareSession(key: key, client: ce, server: se, isClient: true)), SharePeer(id: id, name: name))
    }

    /// Answers a "hi" from a Mac that was let in (ShareHub decides who is).
    static func helloAsServer(_ line: ShareLine, first m: ShareMsg, me: ShareMe) async throws -> (ShareChannel, SharePeer) {
        let sk = me.key.publicKey.rawRepresentation
        guard m.t == "hi", let ce = m.bytes, ce.count == 32, let ck = m.signingKey, ck.count == 32, ck != sk,
              let pub = try? Curve25519.Signing.PublicKey(rawRepresentation: ck),
              let theirs = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: ce) else { throw ShareError.garbled }
        let eph = Curve25519.KeyAgreement.PrivateKey(), se = eph.publicKey.rawRepresentation, name = validName(m.name)
        let t = ShareHello.transcript(clientEph: ce, serverEph: se, clientKey: ck, serverKey: sk, clientName: name, serverName: me.name)
        try await say(line, ShareMsg(t: "hi", name: me.name, k: se.base64EncodedString(), p: sk.base64EncodedString(),
                                     sig: try me.key.signature(for: ShareHello.signed(t, role: "s")).base64EncodedString()))
        guard let sig = try await hear(line, "auth").signature, pub.isValidSignature(sig, for: ShareHello.signed(t, role: "c")) else { throw ShareError.refused }
        let key = ShareHello.key(secret: try eph.sharedSecretFromKeyAgreement(with: theirs), transcript: t)
        return (ShareChannel(line, ShareSession(key: key, client: ce, server: se, isClient: false)), SharePeer(id: ShareHello.id(ck), name: name))
    }

    // MARK: How fast

    /// Measured on the real connection: a round trip, then a quarter megabyte, then three more if that was quick.
    static func measure(_ ch: ShareChannel) async throws -> (rate: Double, rtt: Double) {
        func ping() async throws { try await ch.say(ShareMsg(t: "ping")); _ = try await ch.hear("pong") }
        var t = Date()
        try await ping()
        let rtt = Date().timeIntervalSince(t)
        let piece = Data(count: ShareWire.chunk)
        t = Date()
        try await ch.push(.filler, piece); try await ping()
        var took = Date().timeIntervalSince(t), sent = piece.count
        if took < 0.3 {
            t = Date()
            for _ in 0..<12 { try await ch.push(.filler, piece) }
            try await ping()
            took = Date().timeIntervalSince(t); sent = 12 * piece.count
        }
        return (ShareETA.rate(bytes: sent, seconds: took, rtt: rtt), rtt)
    }

    // MARK: Sending

    struct Offer: Sendable {
        var file: String, size: Int64, folder: Bool, secs: Double, rate: Double, route: String
    }

    /// Offers the file, waits for the yes, sends it in pieces. Returns the name it was saved under.
    static func send(_ ch: ShareChannel, url: URL, offer o: Offer, progress: @Sendable (Int64) -> Void) async throws -> String {
        try await ch.say(ShareMsg(t: "offer", file: o.file, size: o.size, folder: o.folder, secs: o.secs, rate: o.rate, route: o.route))
        let a = try await ch.hear()
        guard a.t == "yes" else { throw a.t == "no" ? ShareError.declined(a.why ?? "no") : ShareError.garbled }
        let f = try FileHandle(forReadingFrom: url)
        defer { try? f.close() }
        var h = SHA256(), done: Int64 = 0
        while done < o.size {
            try Task.checkCancellation()
            guard let piece = try f.read(upToCount: Int(min(Int64(ShareWire.chunk), o.size - done))), !piece.isEmpty else { throw ShareError.damaged }
            h.update(data: piece)
            try await ch.push(.data, piece)
            done += Int64(piece.count)
            progress(done)
        }
        try await ch.say(ShareMsg(t: "done", sha: hex(h.finalize())))
        let r = try await ch.hear()
        guard r.t == "saved" else { throw r.t == "bad" ? ShareError.damaged : ShareError.garbled }
        return r.file ?? o.file
    }

    // MARK: Messages

    /// Says one message and waits for "ok". A Mac on the LAN may first ask its person whether you may write, so the
    /// wait is long; "no" is a refusal ("no": the person said no or did not answer, "off": it takes no messages).
    /// `id`: the message's own id, so a reaction can point at it and a message sent twice is kept once.
    /// Returns false when it waits on the other Mac for its person's yes ("ok" with why "wait").
    @discardableResult
    static func tell(_ ch: ShareChannel, _ text: String, id: String? = nil) async throws -> Bool {
        let t = ShareText.clean(text)
        guard !t.isEmpty else { throw ShareError.garbled }
        try await ch.say(ShareMsg(t: "say", id: id, text: t))
        let a = try await ch.hear()
        guard a.t == "ok" else { throw a.t == "no" ? ShareError.declined(a.why ?? "no") : ShareError.garbled }
        return a.why != "wait"
    }

    /// A reaction to message `ref` (one of ShareText.reactions; empty takes it back).
    static func react(_ ch: ShareChannel, to ref: String, _ emoji: String) async throws {
        guard ShareText.noteID(ref) != nil, emoji.isEmpty || ShareText.reactions.contains(emoji) else { throw ShareError.garbled }
        try await ch.say(ShareMsg(t: "react", id: ref, text: emoji))
        let a = try await ch.hear()
        guard a.t == "ok" else { throw a.t == "no" ? ShareError.declined(a.why ?? "no") : ShareError.garbled }
    }

    static func hex<D: Sequence>(_ d: D) -> String where D.Element == UInt8 { d.map { String(format: "%02x", $0) }.joined() }

    // MARK: Receiving

    /// What the receiving side needs from the app.
    struct Inbox: Sendable {
        /// Free bytes where files go.
        var room: @Sendable () -> Int64?
        /// Asks the person. The offer's name is already clean; the peer is the one in the keychain, not what it says now.
        var decide: @Sendable (Offer, SharePeer) async -> Bool
        /// A new hidden file to write into.
        var start: @Sendable () throws -> URL
        /// Moves the finished file to its place (never over another one) and marks it as from the network.
        var keep: @Sendable (URL, String) throws -> URL
        var progress: @Sendable (Offer, Int64) -> Void = { _, _ in }
        /// A message came, with its id if it gave a good one. The text is already clean.
        var message: @Sendable (String, String?, SharePeer) async -> Heard = { _, _, _ in .refused }
        /// A reaction to one of this Mac's messages: true when taken.
        var react: @Sendable (String, String, SharePeer) async -> Bool = { _, _, _ in false }
        /// A ping: what became of it.
        var nudge: @Sendable (SharePeer) async -> Nudged = { _ in .friend }
        /// A call: takes the connection over until the call ends.
        var call: @Sendable (ShareChannel, SharePeer) async -> Void = { ch, _ in try? await ch.say(ShareMsg(t: "no", why: "friend")) }
        /// Two Macs in step (Sync/SyncWire.swift): a word about the pair, and everything the other Mac has.
        var pair: @Sendable (SyncWord, SharePeer) async -> Bool = { _, _ in false }
        var match = SyncDesk()
    }

    /// What became of a message: shown, held until the person lets that Mac write, or turned down.
    enum Heard: Sendable { case taken, waiting, refused }

    /// After the key: answers pings, takes filler for the measurement, then one offer, message, ping or call. Returns
    /// the saved file, or nil when the person said no or it was anything else.
    static func receive(_ ch: ShareChannel, from peer: SharePeer, inbox: Inbox) async throws -> URL? {
        var filler = 0
        while true {
            let (kind, body) = try await ch.next()
            switch kind {
            case .filler:
                filler += body.count
                guard filler <= ShareWire.probeMax else { throw ShareError.tooBig }
            case .data, .voice: throw ShareError.garbled
            case .msg:
                guard let m = ShareMsg.read(body, max: ShareWire.msgMax) else { throw ShareError.garbled }
                if m.t == "ping" { try await ch.say(ShareMsg(t: "pong", v: ShareWire.sync)); continue }
                if m.t == "nudge" {
                    switch await inbox.nudge(peer) {
                    case .shown: try await ch.say(ShareMsg(t: "ok"))
                    case .quiet: try await ch.say(ShareMsg(t: "ok", why: "quiet"))
                    case let no: try await ch.say(ShareMsg(t: "no", why: no.rawValue))
                    }
                    return nil
                }
                if m.t == "call" { await inbox.call(ch, peer); return nil }
                if m.t == "pair" {
                    let taken = if let w = m.text.flatMap(SyncWord.init) { await inbox.pair(w, peer) } else { false }
                    try await ch.say(taken ? ShareMsg(t: "ok") : ShareMsg(t: "no", why: "no"))
                    return nil
                }
                if m.t == "match" { try await answer(ch, m, from: peer, desk: inbox.match); return nil }
                if m.t == "say" {
                    let text = ShareText.clean(m.text ?? "")
                    guard !text.isEmpty else { throw ShareError.garbled }
                    switch await inbox.message(text, ShareText.noteID(m.id), peer) {
                    case .taken: try await ch.say(ShareMsg(t: "ok"))
                    case .waiting: try await ch.say(ShareMsg(t: "ok", why: "wait"))
                    case .refused: try await ch.say(ShareMsg(t: "no", why: "no"))
                    }
                    return nil
                }
                if m.t == "react" {
                    guard let ref = ShareText.noteID(m.id), let e = m.text, e.isEmpty || ShareText.reactions.contains(e) else { throw ShareError.garbled }
                    let taken = await inbox.react(ref, e, peer)
                    try await ch.say(taken ? ShareMsg(t: "ok") : ShareMsg(t: "no", why: "no"))
                    return nil
                }
                guard m.t == "offer", let raw = short(m.file, 1024), let size = m.size, size >= 0 else { throw ShareError.garbled }
                var name = ShareName.clean(raw)
                if m.folder == true, !name.lowercased().hasSuffix(".zip") { name += ".zip" }
                let o = Offer(file: name, size: size, folder: m.folder == true, secs: max(0, m.secs ?? 0), rate: max(0, m.rate ?? 0),
                              route: m.route == "Tailscale" ? "Tailscale" : "LAN")
                return try await take(ch, o, from: peer, inbox: inbox)
            }
        }
    }

    private static func take(_ ch: ShareChannel, _ o: Offer, from peer: SharePeer, inbox: Inbox) async throws -> URL? {
        // The size is the other Mac's word: adding to it could overflow and stop the app.
        if let room = inbox.room(), room - ShareWire.spare < o.size {
            try await ch.say(ShareMsg(t: "no", why: "space")); return nil
        }
        guard await inbox.decide(o, peer) else { try await ch.say(ShareMsg(t: "no", why: "no")); return nil }
        try await ch.say(ShareMsg(t: "yes"))
        let part = try inbox.start()
        var kept = false
        defer { if !kept { try? FileManager.default.removeItem(at: part) } }
        let f = try FileHandle(forWritingTo: part)
        var h = SHA256(), got: Int64 = 0
        do {
            while got < o.size {
                let (kind, body) = try await ch.next()
                guard kind == .data, !body.isEmpty, Int64(body.count) <= o.size - got else { throw ShareError.garbled }
                try f.write(contentsOf: body)
                h.update(data: body)
                got += Int64(body.count)
                inbox.progress(o, got)
            }
            try f.close()
        } catch { try? f.close(); throw error }
        let end = try await ch.hear("done")
        guard end.sha == hex(h.finalize()) else { try? await ch.say(ShareMsg(t: "bad")); throw ShareError.damaged }
        let url = try inbox.keep(part, o.file)
        kept = true
        try await ch.say(ShareMsg(t: "saved", file: url.lastPathComponent))
        return url
    }
}

/// A connection after the key: every frame sealed with this connection's keys.
final class ShareChannel: @unchecked Sendable {
    let line: ShareLine
    private var session: ShareSession
    private let lock = NSLock()

    init(_ line: ShareLine, _ session: ShareSession) { self.line = line; self.session = session }

    func push(_ kind: ShareKind, _ body: Data) async throws {
        let sealed = try lock.withLock { try session.seal(kind, body) }
        try await line.send(ShareWire.frame(sealed))
    }
    func next() async throws -> (ShareKind, Data) {
        let d = try await ShareTalk.frame(line, max: ShareWire.sealedMax)
        return try lock.withLock { try session.open(d) }
    }
    func say(_ m: ShareMsg) async throws { try await push(.msg, m.data()) }
    func hear(_ want: String? = nil) async throws -> ShareMsg {
        let (kind, body) = try await next()
        guard kind == .msg, let m = ShareMsg.read(body, max: ShareWire.msgMax), want == nil || m.t == want else { throw ShareError.garbled }
        return m
    }
}
