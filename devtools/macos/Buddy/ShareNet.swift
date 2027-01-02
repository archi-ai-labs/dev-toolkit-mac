import CryptoKit
import Foundation
import Network
import Security
import SystemConfiguration

// Buddy to buddy over the network: one TCP port for LAN and Tailscale. Your own Macs are found with `tailscale status`
// and let in when `tailscale whois` says their address is on your account. Other Macs on the LAN find this one by
// Bonjour, and are let in, only during the ten minutes you open the LAN. Anyone else is cut off before a byte is read,
// and five failed tries from one address shut it out for ten minutes.

/// A TCP connection as a byte line. Every read has a time limit; a stuck connection ends.
final class NetLine: ShareLine, @unchecked Sendable {
    let conn: NWConnection
    private let q = DispatchQueue(label: "share.line")
    private let lock = NSLock()
    private var wait: Double

    init(_ c: NWConnection, wait: Double = ShareWire.idle) { conn = c; self.wait = wait }

    /// Waits this long for each read from now on.
    func limit(_ seconds: Double) { lock.withLock { wait = seconds } }

    var host: String {
        if case .hostPort(let h, _) = conn.endpoint { return "\(h)".split(separator: "%").first.map(String.init) ?? "\(h)" }
        return "\(conn.endpoint)"
    }
    /// The address actually reached: for a Mac found by Bonjour, what its name resolved to.
    var reached: String? {
        guard case .hostPort(let h, _)? = conn.currentPath?.remoteEndpoint else { return nil }
        return "\(h)".split(separator: "%").first.map(String.init)
    }

    /// Opens it and waits until it is ready, at most `within` seconds.
    func start(within: Double) async throws {
        let once = Once()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                conn.stateUpdateHandler = { state in
                    switch state {
                    case .ready: if once.first() { c.resume() }
                    case .failed, .cancelled, .waiting: if once.first() { c.resume(throwing: ShareError.closed) }
                    default: break
                    }
                }
                conn.start(queue: q)
                q.asyncAfter(deadline: .now() + within) { [conn] in if once.first() { conn.cancel(); c.resume(throwing: ShareError.timeout) } }
            }
        } onCancel: { conn.cancel() }
    }

    static func open(_ to: NWEndpoint, within: Double = 4) async throws -> NetLine {
        let p = NWParameters.tcp
        p.preferNoProxies = true
        let line = NetLine(NWConnection(to: to, using: p))
        try await line.start(within: within)
        return line
    }

    func send(_ d: Data) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            conn.send(content: d, completion: .contentProcessed { e in if e == nil { c.resume() } else { c.resume(throwing: ShareError.closed) } })
        }
    }

    func read(_ n: Int) async throws -> Data {
        let seconds = lock.withLock { wait }, once = Once()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Data, Error>) in
                let timer = DispatchWorkItem { [conn] in if once.first() { conn.cancel(); c.resume(throwing: ShareError.timeout) } }
                q.asyncAfter(deadline: .now() + seconds, execute: timer)
                conn.receive(minimumIncompleteLength: n, maximumLength: n) { data, _, _, error in
                    timer.cancel()
                    guard once.first() else { return }
                    if let data, data.count == n, error == nil { c.resume(returning: data) } else { c.resume(throwing: ShareError.closed) }
                }
            }
        } onCancel: { conn.cancel() }
    }

    func close() { conn.cancel() }
}

/// True the first time only.
final class Once: @unchecked Sendable {
    private let lock = NSLock(); private var done = false
    func first() -> Bool { lock.withLock { if done { return false }; done = true; return true } }
}

// MARK: This Mac

/// This Mac's signing key (its id), its name, and the LAN Macs you took a file from before.
enum ShareSelf {
    static let service = "local.devtools.share"
    private static let d = UserDefaults.standard
    private static let account = "identity"
    nonisolated(unsafe) private static var cached: Curve25519.Signing.PrivateKey?
    private static let lock = NSLock()

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    /// Made once and kept in the login keychain. Never a keychain question: a key that can't be read quietly is
    /// replaced for this run only (the Mac then looks new to the others, nothing worse).
    static var key: Curve25519.Signing.PrivateKey {
        lock.withLock {
            if let k = cached { return k }
            dropPairing()
            if let s = KeychainTrust.readSecret(base, quiet: true), let raw = Data(base64Encoded: s), let k = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
                cached = k; return k
            }
            let k = Curve25519.Signing.PrivateKey()
            if SecItemCopyMatching(base as CFDictionary, nil) == errSecItemNotFound {
                let value = k.rawRepresentation.base64EncodedString()
                var item = base
                item[kSecValueData as String] = Data(value.utf8)
                item[kSecAttrLabel as String] = "Dev Buddy · " + L("key for sending files", "khoá gửi file")
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
                if let access = KeychainTrust.access() { item[kSecAttrAccess as String] = access }
                if SecItemAdd(item as CFDictionary, nil) == errSecSuccess { KeychainTrust.sealed(base, value) }
            }
            cached = k; return k
        }
    }

    /// Before 1.26 Macs were paired with a code: those keys and names go, once.
    private static func dropPairing() {
        guard !d.bool(forKey: "share.v2") else { return }
        for row in d.array(forKey: "share.peers") as? [[String: Any]] ?? [] {
            guard let id = row["id"] as? String else { continue }
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: id]
            SecItemDelete(q as CFDictionary); KeychainTrust.forget(q)
        }
        d.removeObject(forKey: "share.peers"); d.removeObject(forKey: "share.id")
        d.set(true, forKey: "share.v2")
    }

    static var name: String {
        ShareTalk.validName((SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName)
    }
    static var me: ShareMe { ShareMe(key: key, name: name) }

    /// LAN Macs you took a file from: id → the name it had then.
    static var known: [String: String] {
        get { (d.dictionary(forKey: "share.known") as? [String: String] ?? [:]).filter { ShareTalk.validID($0.key) != nil } }
        set { d.set(newValue, forKey: "share.known") }
    }
    /// LAN Macs you marked as trusted friends: id → the address it last came from. They may write while the LAN is
    /// shut (by their key: the address only says where to knock). At most 50.
    static var friends: [String: String] {
        get { (d.dictionary(forKey: "share.friends") as? [String: String] ?? [:]).filter { ShareTalk.validID($0.key) != nil } }
        set { d.set(newValue.count > 50 ? Dictionary(uniqueKeysWithValues: newValue.prefix(50).map { ($0.key, $0.value) }) : newValue, forKey: "share.friends") }
    }

    /// The names you gave other Macs, on this Mac only: id → nickname.
    static var nicknames: [String: String] {
        get { (d.dictionary(forKey: "share.nicknames") as? [String: String] ?? [:]).filter { ShareTalk.validID($0.key) != nil } }
        set { d.set(newValue, forKey: "share.nicknames") }
    }
    /// What to call a Mac: your nickname for it, else Tailscale's name for your own Macs, else the name it gave itself.
    static func label(_ id: String?, _ name: String, device: String? = nil) -> String {
        id.flatMap { nicknames[$0] } ?? device ?? name
    }
    /// A nickname as typed: cleaned like a Mac's name, at most 40 characters; nil when nothing is left.
    static func nickname(_ s: String) -> String? {
        let t = ShareText.clean(s).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : String(t.prefix(40))
    }

    static func remember(_ p: SharePeer) {
        guard p.trust != .mine else { return }
        var k = known; k[p.id] = p.name
        if k.count > 200 { k = Dictionary(uniqueKeysWithValues: k.prefix(200).map { ($0.key, $0.value) }) }
        known = k
    }

    /// Whether this Mac has a Tailscale address now.
    static var onTailnet: Bool {
        var ifs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifs) == 0, let first = ifs else { return false }
        defer { freeifaddrs(ifs) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            guard let a = p.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            if ShareAddr.tailnet(String(decoding: host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)) { return true }
        }
        return false
    }
}

// MARK: Tailscale

/// What Tailscale says: which account this Mac is signed in to, the other Macs on it, and whose an address is.
/// Tailscale proves where a packet comes from, so an address of the same account is one of your own Macs.
enum ShareTailnet {
    static let tools = ["/Applications/Tailscale.app/Contents/MacOS/Tailscale", "/opt/homebrew/bin/tailscale", "/usr/local/bin/tailscale"]
    static var tool: String? { tools.first(where: FileManager.default.isExecutableFile) }

    struct Mac: Sendable, Equatable { var ip: String, name: String }

    private static func run(_ args: [String]) async -> Any? {
        guard let tool else { return nil }
        return await Task.detached { () -> Any? in
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
            p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return nil }
            let kill = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: kill)
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit(); kill.cancel()
            return try? JSONSerialization.jsonObject(with: data)
        }.value
    }
    private static func number(_ v: Any?) -> Int64? { (v as? NSNumber)?.int64Value }

    /// This Mac's account, and your other Macs that are online.
    static func status() async -> (me: Int64, macs: [Mac])? {
        guard let root = await run(["status", "--json"]) as? [String: Any], let me = number((root["Self"] as? [String: Any])?["UserID"]) else { return nil }
        let peers = (root["Peer"] as? [String: [String: Any]] ?? [:]).values
        let macs = peers.compactMap { p -> Mac? in
            guard number(p["UserID"]) == me, p["Online"] as? Bool == true, (p["OS"] as? String)?.lowercased() == "macos",
                  let ip = (p["TailscaleIPs"] as? [String])?.first(where: ShareAddr.tailnet) else { return nil }
            return Mac(ip: ip, name: ShareTalk.validName(p["HostName"] as? String))
        }
        return (me, Array(macs.sorted { $0.name < $1.name }.prefix(32)))
    }

    nonisolated(unsafe) private static var owners: [String: (owner: Int64?, device: String?, at: Date)] = [:], mine: (Int64, Date)?
    private static let lock = NSLock()

    /// True when `ip` belongs to the account this Mac is signed in to. Asked of Tailscale, kept 10 minutes.
    static func isMine(_ ip: String) async -> Bool {
        let now = Date()
        var me = lock.withLock { mine.flatMap { now.timeIntervalSince($0.1) < 600 ? $0.0 : nil } }
        if me == nil, let s = await status() { me = s.me; lock.withLock { mine = (s.me, now) } }
        guard let me else { return false }
        if let c = lock.withLock({ owners[ip] }), now.timeIntervalSince(c.at) < 600 { return c.owner == me }
        let who = await run(["whois", "--json", ip]) as? [String: Any]
        let owner = number((who?["UserProfile"] as? [String: Any])?["ID"])
        let node = who?["Node"] as? [String: Any]
        let shown = ((node?["Hostinfo"] as? [String: Any])?["Hostname"] as? String) ?? (node?["ComputedName"] as? String)
        lock.withLock { owners[ip] = (owner, shown.map { ShareTalk.validName($0) }, now) }
        return owner == me
    }

    /// The device name Tailscale has for `ip`, once `isMine` asked about it: told by Tailscale, not by the caller.
    static func device(_ ip: String) -> String? { lock.withLock { owners[ip]?.device } }
}

// MARK: The hub

/// A Mac files can go to, found by looking.
struct ShareTarget: Sendable, Equatable {
    /// nil: one of your Macs whose buddy is off (it can't take a file now).
    var id: String?
    var name: String, trust: ShareTrust, route: String
    var endpoint: NWEndpoint?
    /// For your own Macs: the name Tailscale has for it.
    var device: String? = nil
    var awake: Bool { id != nil }
    /// The address it is reached at, if it is one.
    var host: String {
        if case .hostPort(let h, _) = endpoint { return "\(h)".split(separator: "%").first.map(String.init) ?? "" }
        return ""
    }
    /// The Mac as a conversation knows it.
    var peer: SharePeer? { id.map { SharePeer(id: $0, name: name, trust: trust, route: route, host: host, device: device) } }
}

final class ShareHub: @unchecked Sendable {
    private let q = DispatchQueue(label: "share.hub")
    private let lock = NSLock()
    private var listener: NWListener?, advertised = false, tries = 0
    private var lanUntil: Date?, off = false
    private var gate = ShareGate(), live = 0, asking = false
    private var incoming: NetLine?

    /// Set by BuddyShare; called off the main thread.
    var decide: @Sendable (ShareTalk.Offer, SharePeer) async -> Bool = { _, _ in false }
    var progress: @Sendable (ShareTalk.Offer, Int64) -> Void = { _, _ in }
    var received: @Sendable (URL, SharePeer) -> Void = { _, _ in }
    var failed: @Sendable (SharePeer) -> Void = { _ in }
    var lanChanged: @Sendable () -> Void = {}
    var problem: @Sendable (String) -> Void = { _ in }
    /// A message from a Mac that was let in: shown, held for your yes, or turned down.
    var message: @Sendable (String, String?, SharePeer) async -> ShareTalk.Heard = { _, _, _ in .refused }
    /// A reaction to one of your messages.
    var react: @Sendable (String, String, SharePeer) async -> Bool = { _, _, _ in false }
    /// A ping, and a call that holds its connection until it ends.
    var nudge: @Sendable (SharePeer) async -> Nudged = { _ in .friend }
    var call: @Sendable (ShareChannel, SharePeer) async -> Void = { ch, _ in try? await ch.say(ShareMsg(t: "no", why: "friend")) }

    /// Two Macs in step: words about the pair, and what the other one has.
    var pair: @Sendable (SyncWord, SharePeer) async -> Bool = { _, _ in false }
    var match = SyncDesk()

    static var receiving: Bool {
        get { UserDefaults.standard.object(forKey: "share.receive") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "share.receive") }
    }

    /// Until when the LAN may send here, nil when it can't.
    var lanOpenUntil: Date? { lock.withLock { lanUntil.flatMap { $0 > Date() ? $0 : nil } } }

    // MARK: Listening

    /// Listens while files may come: your Macs on Tailscale, or the LAN for its ten minutes. Bonjour only for the LAN.
    func refresh() {
        let (want, show) = lock.withLock { () -> (Bool, Bool) in
            let lan = lanUntil.map { $0 > Date() } ?? false
            // Friends knock at the address they know, so the LAN is listened to for them, without Bonjour.
            return (!off && Self.receiving && (lan || ShareSelf.onTailnet || !ShareSelf.friends.isEmpty), !off && Self.receiving && lan)
        }
        q.async { [self] in
            if !want { listener?.cancel(); listener = nil; return }
            if listener == nil || advertised != show { listener?.cancel(); listener = nil; listen(show: show) }
        }
    }

    private func listen(show: Bool) {
        let p = NWParameters.tcp
        p.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: p, on: NWEndpoint.Port(rawValue: ShareWire.port)!) else { return problem(L("Port \(ShareWire.port) is in use", "Cổng \(ShareWire.port) đang bận")) }
        // Bonjour only says this Mac is here, and its id: nothing else.
        if show { l.service = NWListener.Service(name: ShareSelf.name, type: ShareWire.service, txtRecord: NWTXTRecord(["id": ShareSelf.me.id])) }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] s in
            guard let self else { return }
            if case .ready = s { q.async { self.tries = 0 } }
            guard case .failed = s else { return }
            q.async {
                guard self.listener === l else { return }
                self.listener = nil
                // Listening again right after the LAN shut: the old listener may still hold the port for a moment.
                self.tries += 1
                if self.tries <= 5 { self.q.asyncAfter(deadline: .now() + 1) { self.refresh() } }
                else { self.tries = 0; self.problem(L("Port \(ShareWire.port) is in use", "Cổng \(ShareWire.port) đang bận")) }
            }
        }
        listener = l; advertised = show
        l.start(queue: q)
    }

    /// Lets the LAN send here for ten minutes. Calling it again starts the ten minutes over.
    func openLAN(for seconds: Double = 600) {
        let until = Date().addingTimeInterval(seconds)
        lock.withLock { lanUntil = until }
        refresh(); lanChanged()
        q.asyncAfter(deadline: .now() + seconds + 0.5) { [self] in
            let ended = lock.withLock { () -> Bool in
                guard lanUntil == until else { return false }
                lanUntil = nil; return true
            }
            if ended { refresh(); lanChanged() }
        }
    }
    func closeLAN() { lock.withLock { lanUntil = nil }; refresh(); lanChanged() }

    /// The buddy was turned off: the port closes, nothing coming in.
    func shutdown() {
        lock.withLock { off = true; lanUntil = nil }
        cancelIncoming()
        q.async { [self] in listener?.cancel(); listener = nil }
    }

    /// Who is let in, before a byte is read: your own Macs on Tailscale, and the LAN while it is open.
    /// Anyone else is cut off at once and told nothing.
    private func accept(_ c: NWConnection) {
        let line = NetLine(c, wait: ShareWire.helloWithin), host = Self.plain(line.host), now = Date().timeIntervalSince1970
        let ok = lock.withLock { () -> Bool in
            guard live < 4, !gate.blocked(host, now: now) else { return false }
            live += 1; return true
        }
        guard ok else { return c.cancel() }
        Task.detached { [self] in
            defer { line.close(); lock.withLock { live -= 1 } }
            let trust: ShareTrust?
            if ShareAddr.tailnet(host) || ShareAddr.tailnet6(host) { trust = await ShareTailnet.isMine(host) ? .mine : nil }
            else if ShareAddr.lan(host) || ShareAddr.lan6(host) || ShareAddr.loopback(host) {
                // Shut LAN: only a friend's key gets past the greeting (checked in serve).
                trust = lanOpenUntil != nil ? .stranger : !ShareSelf.friends.isEmpty ? .friend : nil
            }
            else { trust = nil }
            guard let trust else { return fail(host) }
            await serve(line, host: host, mine: trust == .mine, friendsOnly: trust == .friend)
        }
    }

    /// "::ffff:192.168.1.5" → "192.168.1.5".
    static func plain(_ host: String) -> String { host.hasPrefix("::ffff:") ? String(host.dropFirst(7)) : host }

    private func fail(_ host: String) { lock.withLock { gate.failed(host, now: Date().timeIntervalSince1970) } }

    private func serve(_ line: NetLine, host: String, mine: Bool, friendsOnly: Bool = false) async {
        // The whole greeting has one deadline, however slowly it trickles in.
        let greeted = Once()
        q.asyncAfter(deadline: .now() + ShareWire.helloWithin + 5) { if greeted.first() { line.close() } }
        do {
            try await line.start(within: 5)
            let first = try await ShareTalk.hear(line)
            switch first.t {
            case "who":
                // Shut LAN: nobody is told who this Mac is; friends already know its id.
                if friendsOnly { return fail(host) }
                let me = ShareSelf.me
                try await ShareTalk.say(line, ShareMsg(t: "me", id: me.id, name: me.name))
            case "hi":
                guard var (ch, peer) = try? await ShareTalk.helloAsServer(line, first: first, me: ShareSelf.me) else { return fail(host) }
                _ = greeted.first()
                line.limit(ShareWire.idle)
                let friends = ShareSelf.friends
                if friendsOnly, friends[peer.id] == nil { return fail(host) }
                peer.trust = mine ? .mine : friends[peer.id] != nil ? .friend : ShareSelf.known[peer.id] != nil ? .known : .stranger
                if peer.trust == .friend, friends[peer.id] != host { var f = friends; f[peer.id] = host; ShareSelf.friends = f }
                peer.route = mine ? "Tailscale" : "LAN"
                peer.host = host
                peer.device = mine ? ShareTailnet.device(host) : nil
                do {
                    if let url = try await ShareTalk.receive(ch, from: peer, inbox: inbox(line)) { ShareSelf.remember(peer); received(url, peer) }
                } catch { if lock.withLock({ incoming === line }) { failed(peer) } }
                lock.withLock { if incoming === line { incoming = nil } }
            default: fail(host)
            }
        } catch { fail(host) }
    }

    /// Stops a file that is coming in.
    func cancelIncoming() { lock.withLock { incoming }?.close() }

    /// `line`: the one a file comes in on, once you said yes to it. A message, ping or call beside it is not the file.
    private func inbox(_ line: NetLine) -> ShareTalk.Inbox {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        return ShareTalk.Inbox(
            room: { (try? dir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage },
            decide: { [self] o, p in
                // One question at a time: a second offer while one is asked is turned down.
                guard lock.withLock({ () -> Bool in if asking { return false }; asking = true; return true }) else { return false }
                defer { lock.withLock { asking = false } }
                guard await decide(o, p) else { return false }
                lock.withLock { incoming = line }
                return true
            },
            start: {
                let u = dir.appendingPathComponent(".devbuddy-\(UUID().uuidString).part")
                guard FileManager.default.createFile(atPath: u.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw ShareError.closed }
                return u
            },
            keep: { part, name in
                for _ in 0..<20 {
                    let free = ShareName.free(name) { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0).path) }
                    let to = dir.appendingPathComponent(free)
                    // Not over anything: a name taken since we looked makes it try the next one.
                    guard (try? FileManager.default.moveItem(at: part, to: to)) != nil else { continue }
                    var u = to, v = URLResourceValues()
                    // From the network: Gatekeeper checks it before it is opened, as with a download.
                    v.quarantineProperties = [kLSQuarantineAgentNameKey as String: "Dev Buddy", kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload]
                    try? u.setResourceValues(v)
                    try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: u.path)
                    return u
                }
                throw ShareError.closed
            },
            progress: { [self] o, n in progress(o, n) },
            message: { [self] text, id, p in
                let heard = await message(text, id, p)
                if heard == .taken { ShareSelf.remember(p) }
                return heard
            },
            react: { [self] ref, e, p in await react(ref, e, p) },
            nudge: { [self] p in await nudge(p) },
            call: { [self] ch, p in await call(ch, p) },
            pair: { [self] w, p in await pair(w, p) },
            match: match)
    }

    // MARK: Looking for Macs

    /// Your Macs on Tailscale (asleep ones too, so you see why they can't take it) and the LAN Macs open right now.
    func scan(within: Double = 1.5) async -> [ShareTarget] {
        async let tail = scanTailnet(within: within)
        async let lan = browse(within: within)
        async let near = knock(within: within)
        let me = ShareSelf.me.id, known = ShareSelf.known, friends = ShareSelf.friends
        var out: [ShareTarget] = []
        for t in await tail where t.id != me { out.append(t) }
        for var t in await lan where t.id != me && !out.contains(where: { $0.id == t.id }) {
            if let id = t.id { t.trust = friends[id] != nil ? .friend : known[id] != nil ? .known : .stranger }
            out.append(t)
        }
        for t in await near where !out.contains(where: { $0.id == t.id }) { out.append(t) }
        return out.sorted { ($0.awake ? 0 : 1, $0.trust == .mine ? 0 : 1, $0.name) < ($1.awake ? 0 : 1, $1.trust == .mine ? 0 : 1, $1.name) }
    }

    private func scanTailnet(within: Double) async -> [ShareTarget] {
        guard let s = await ShareTailnet.status() else { return [] }
        return await withTaskGroup(of: ShareTarget.self) { g in
            for m in s.macs {
                g.addTask {
                    let to = NWEndpoint.hostPort(host: .init(m.ip), port: .init(rawValue: ShareWire.port)!)
                    var t = ShareTarget(id: nil, name: m.name, trust: .mine, route: "Tailscale", endpoint: to, device: m.name)
                    guard let line = try? await NetLine.open(to, within: within) else { return t }
                    defer { line.close() }
                    line.limit(within)
                    try? await ShareTalk.say(line, ShareMsg(t: "who"))
                    if let r = try? await ShareTalk.hear(line, "me"), let id = ShareTalk.validID(r.id) { t.id = id; t.name = ShareTalk.validName(r.name) }
                    return t
                }
            }
            var out: [ShareTarget] = []
            for await t in g { out.append(t) }
            return out
        }
    }

    /// Friends not shown by Bonjour (their LAN shut): their port, at the address they last came from, opens or not.
    private func knock(within: Double) async -> [ShareTarget] {
        let names = ShareSelf.known
        return await withTaskGroup(of: ShareTarget?.self) { g in
            for (id, host) in ShareSelf.friends {
                g.addTask {
                    guard let t = Self.target(id: id, name: names[id] ?? "Mac", trust: .friend, route: "LAN", host: host),
                          let to = t.endpoint, let line = try? await NetLine.open(to, within: within) else { return nil }
                    line.close()
                    return t
                }
            }
            var out: [ShareTarget] = []
            for await t in g { if let t { out.append(t) } }
            return out
        }
    }

    private func browse(within: Double) async -> [ShareTarget] {
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: ShareWire.service, domain: nil), using: .tcp)
        let seen = Box([ShareTarget]())
        b.browseResultsChangedHandler = { results, _ in
            seen.set(results.compactMap { r in
                guard case .service(let name, _, _, _) = r.endpoint, case .bonjour(let txt) = r.metadata,
                      let id = ShareTalk.validID(txt.dictionary["id"]) else { return nil }
                return ShareTarget(id: id, name: ShareTalk.validName(name), trust: .stranger, route: "LAN", endpoint: r.endpoint)
            })
        }
        b.start(queue: q)
        try? await Task.sleep(for: .seconds(within))
        b.cancel()
        return seen.get()
    }

    /// Says one message to a Mac. The Mac that answers must have the id of the one you write to.
    /// False when it waits on that Mac for its person's yes.
    @discardableResult
    func tell(_ t: ShareTarget, _ text: String, id: String? = nil) async throws -> Bool {
        let ch = try await connect(t)
        defer { ch.line.close() }
        (ch.line as? NetLine)?.limit(ShareWire.tellWithin)
        return try await ShareTalk.tell(ch, text, id: id)
    }

    /// A reaction to message `ref`, which that Mac has.
    func react(_ t: ShareTarget, to ref: String, _ emoji: String) async throws {
        let ch = try await connect(t)
        defer { ch.line.close() }
        (ch.line as? NetLine)?.limit(ShareWire.tellWithin)
        try await ShareTalk.react(ch, to: ref, emoji)
    }

    /// Taps the person at that Mac on the shoulder: the round trip, and whether it only left a mark.
    func ping(_ t: ShareTarget) async throws -> (rtt: Double, quiet: Bool) {
        let ch = try await connect(t)
        defer { ch.line.close() }
        (ch.line as? NetLine)?.limit(ShareWire.helloWithin)
        return try await ShareTalk.nudge(ch)
    }

    /// Where to reach a Mac that wrote here, without looking: the address it came from, on the share port.
    static func target(id: String, name: String, trust: ShareTrust, route: String, host: String) -> ShareTarget? {
        guard ShareAddr.tailnet(host) || ShareAddr.lan(host) || ShareAddr.tailnet6(host) || ShareAddr.lan6(host) else { return nil }
        return ShareTarget(id: id, name: name, trust: trust, route: route,
                           endpoint: .hostPort(host: .init(host), port: .init(rawValue: ShareWire.port)!))
    }

    /// Connects to a Mac found by `scan`; the Mac that answers must have the id seen then.
    func connect(_ t: ShareTarget) async throws -> ShareChannel {
        guard let to = t.endpoint, let id = t.id else { throw ShareError.closed }
        let line = try await NetLine.open(to)
        line.limit(ShareWire.helloWithin)
        do {
            let (ch, _) = try await ShareTalk.helloAsClient(line, me: ShareSelf.me, expect: id)
            line.limit(ShareWire.idle)
            // A friend's key answered: where it is now is where to knock next time (the address only, never trust).
            if var f = Optional(ShareSelf.friends), f[id] != nil, let h = line.reached.map(Self.plain), ShareAddr.lan(h) || ShareAddr.lan6(h), f[id] != h {
                f[id] = h; ShareSelf.friends = f
            }
            return ch
        } catch { line.close(); throw error }
    }
}

final class Box<T>: @unchecked Sendable {
    private let lock = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    func get() -> T { lock.withLock { v } }
    func set(_ n: T) { lock.withLock { v = n } }
}
