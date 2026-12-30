import Foundation
import dnssd

// Asks about a `NetAsk`, and only about that: the DNS this Mac uses, the registry that is in charge of it (RDAP: free, public,
// no key), and the lists of bad sites and attackers behind Quad9 (NetLists.swift). Which registry that is comes from IANA's list,
// fetched without saying what it is for. The link itself is never opened here; that is NetPage.swift, on a press.
// Answers stay in memory only.

enum NetReply: Sendable { case ok(Data), missing, silent }
struct NetQuestion: Hashable, Sendable {
    enum Kind: UInt16, Sendable { case a = 1, ns = 2, name = 12, mx = 15, txt = 16, aaaa = 28 }
    var name: String, kind: Kind
}
/// The three ways out; tests put made-up answers here.
struct NetWires: Sendable {
    var get: @Sendable (URL) async -> NetReply
    /// nil: no answer. Empty: there is none.
    var dns: @Sendable (NetQuestion) async -> [String]?
    /// Quad9; `true`: the one that leaves bad sites out, `false`: the one that does not. nil: no answer.
    var quad: @Sendable (NetQuestion, Bool) async -> NetReplyDNS? = { _, _ in nil }
}

@MainActor
final class NetLookup {
    static let keep: TimeInterval = 3600, keepList: TimeInterval = 86_400, most = 60, perMinute = 10
    let wires: NetWires, patience: Double, clock: () -> TimeInterval, popular: @Sendable (String) -> Int?
    /// Whether Quad9 may be asked. Its pages allow everybody to use it and say nothing about apps given to others, so there it is off
    /// until somebody switches it on; then the card says that it was not asked.
    var quad9: () -> Bool = { true }
    private var known: [NetAsk: (facts: NetFacts, at: TimeInterval)] = [:]
    private var lists: [String: (data: Data, at: TimeInterval)] = [:]
    private var running: [NetAsk: Task<NetFacts, Never>] = [:]
    private var byItself: [TimeInterval] = []

    init(wires: NetWires = .real, patience: Double = 5, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         popular: @escaping @Sendable (String) -> Int? = { PopularSites.shared.among($0) }) {
        self.wires = wires; self.patience = patience; self.clock = clock; self.popular = popular
    }

    /// Answered within the hour: nothing is asked again.
    func remembered(_ ask: NetAsk) -> NetFacts? { known[ask].flatMap { clock() - $0.at < Self.keep ? $0.facts : nil } }

    func forget() { known = [:] }

    /// Whether it may ask without a press now: not on a low battery, and not for a whole list of links copied one by one.
    func mayByItself(saving: Bool) -> Bool {
        let now = clock()
        byItself.removeAll { now - $0 > 60 }
        guard !saving, byItself.count < Self.perMinute else { return false }
        byItself.append(now)
        return true
    }

    func look(_ ask: NetAsk) async -> NetFacts {
        if let f = remembered(ask) { return f }
        if let task = running[ask] { return await task.value }
        let quad = quad9(), task = Task { await self.fetch(ask, quad) }
        running[ask] = task
        let f = await task.value
        running[ask] = nil
        if quad == quad9(), f.registry != .quiet, f.dns, f.filter != .quiet || f.listed != .quiet {   // half an answer is asked for again next time
            if known.count >= Self.most, let oldest = known.min(by: { $0.value.at < $1.value.at })?.key { known[oldest] = nil }
            known[ask] = (f, clock())
        }
        return f
    }

    private func fetch(_ ask: NetAsk, _ quad: Bool) async -> NetFacts {
        var wires = wires
        if !quad { wires.quad = { _, _ in nil } }
        var f = switch ask {
        case .address(let a): await fetch(address: a, ask, wires)
        case .domain(let d): await fetch(domain: d, ask, wires)
        }
        if !quad { switch ask { case .address: f.listed = .off; case .domain: f.filter = .off } }
        return f
    }

    private func fetch(address a: String, _ ask: NetAsk, _ wires: NetWires) async -> NetFacts {
        guard let one = IPAddress.parse(a) else { return NetFacts() }
        let time = patience
        async let name = Self.within(time) { await wires.dns(.init(name: one.reverse, kind: .name)) } ?? nil
        async let by = Self.within(time) { await Self.runBy(one, wires) } ?? nil
        async let bad = Self.within(time) { await wires.quad(NetList.attackers(one), false) } ?? nil
        async let exit = Self.within(time) { () async -> NetReplyDNS? in
            guard let q = NetList.tor(one) else { return nil }
            return await wires.quad(q, false)
        } ?? nil
        var f = await registry(ask)
        let said = await name
        f.dns = said != nil; f.name = said?.first.flatMap(Self.host)
        (f.runBy, f.kindOf) = await by ?? (nil, nil)
        f.listed = NetList.listed(await bad); f.tor = NetList.exit(await exit)
        return f
    }

    private func fetch(domain d: String, _ ask: NetAsk, _ wires: NetWires) async -> NetFacts {
        let time = patience, popular = popular, end = clock() + patience
        async let system = Self.within(time) { () async -> [String]? in
            let four = await wires.dns(.init(name: d, kind: .a))
            return four?.isEmpty == false ? four : await wires.dns(.init(name: d, kind: .aaaa)) ?? four
        } ?? nil
        async let servers = Self.within(time) { await wires.dns(.init(name: d, kind: .ns)) } ?? nil
        async let mail = Self.within(time) { await wires.dns(.init(name: d, kind: .mx)) } ?? nil
        async let filter = Self.within(time * 0.7) { await Self.filter(d, wires) } ?? (.quiet, [])
        async let known = Self.within(time) { popular(d) } ?? nil
        async let paper = registry(ask)
        let said = await system, (verdict, listed) = await filter
        // Quad9's word on where it is comes first: the DNS of some providers sends names they block to a page of their own.
        // A public name can point into a private network; such an address is not sent anywhere.
        let one = (listed.sorted() + (said ?? []).sorted()).lazy.compactMap(IPAddress.parse).first
        let by: (String?, NetKind?)? = if let one, one.ask != nil { await Self.within(max(0.1, end - clock())) { await Self.runBy(one, wires) } ?? nil } else { nil }
        var f = await paper
        f.dns = said != nil; f.address = one?.text; f.filter = verdict
        (f.runBy, f.kindOf) = by ?? (nil, nil)
        let names = await servers ?? []
        f.dnsBy = NetList.company(names.sorted().first, itself: d); f.own = NetLikes.own(names, NetLikes.of(host: d, domain: d))
        if let first = await mail?.sorted().first?.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).last {
            if first.isEmpty || first == "." { f.noMail = true } else { f.mailBy = NetList.company(String(first), itself: d) }
        }
        f.popular = await known
        return f
    }
    /// Whether the site is on Quad9's list, and its addresses. A block counts only when its unfiltered service knows the name.
    private nonisolated static func filter(_ d: String, _ w: NetWires) async -> (NetFacts.Filter, [String]) {
        guard let r = await w.quad(.init(name: d, kind: .a), true) else { return (.quiet, []) }
        if r.blocked {
            guard let open = await w.quad(.init(name: d, kind: .a), false) else { return (.quiet, []) }
            return open.code == 0 ? (.blocked, open.records) : open.code == 3 ? (.absent, []) : (.quiet, [])
        }
        return r.absent ? (.absent, []) : r.code == 0 ? (.clean, r.records) : (.quiet, [])
    }
    private nonisolated static func runBy(_ a: IPAddress, _ w: NetWires) async -> (String?, NetKind?)? {
        guard let r = await w.quad(NetList.origin(a), false), let n = NetList.number(r.records) else { return nil }
        return (await w.quad(NetList.network(n), false).flatMap { NetList.owner($0.records) } ?? "AS\(n)", NetKind.of(n))
    }

    /// A name out of the DNS: anybody can write anything there.
    private static func host(_ s: String) -> String? {
        let h = s.hasSuffix(".") ? String(s.dropLast()) : s
        return !h.isEmpty && h.utf8.count <= 253 && h.utf8.allSatisfy { $0 > 32 && $0 < 127 } ? h : nil
    }

    private func registry(_ ask: NetAsk) async -> NetFacts {
        var f = NetFacts()
        let end = clock() + patience, wires = wires
        let file = switch ask { case .domain: "dns"; case .address(let a): a.contains(":") ? "ipv6" : "ipv4" }
        var list = lists[file].flatMap { clock() - $0.at < Self.keepList ? $0.data : nil }
        if list == nil, case .ok(let d)? = await Self.within(patience, { await wires.get(URL(string: "https://data.iana.org/rdap/\(file).json")!) }), d.starts(with: "{".utf8) {
            lists[file] = (d, clock()); list = d
        }
        guard let list else { return f }
        guard let url = NetAnswer.server(list, for: ask) else { f.registry = .closed; return f }
        switch await Self.within(max(0.1, end - clock()), { await wires.get(url) }) {
        case .ok(let d)?: if !NetAnswer.read(d, for: ask, into: &f) { f = NetFacts() }
        case .missing?: f.registry = .unknown
        case .silent?, nil: break
        }
        return f
    }

    /// Its result, or nil when it takes longer. It is not waited for, whether or not it can be stopped.
    nonisolated static func within<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
        let once = Once<T>()
        return await withCheckedContinuation { c in
            once.wait(c)
            let task = Task { once.end(await work()) }
            Task { try? await Task.sleep(for: .seconds(seconds)); once.end(nil); task.cancel() }
        }
    }
    private final class Once<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var c: CheckedContinuation<T?, Never>?
        func wait(_ c: CheckedContinuation<T?, Never>) { lock.withLock { self.c = c } }
        func end(_ v: T?) { lock.withLock { let was = c; c = nil; return was }?.resume(returning: v) }
    }
}

extension NetWires {
    static let real = NetWires(get: { await NetFetch.shared.get($0) }, dns: { await NetDNS.ask($0) }, quad: { q, filtered in
        guard let body = NetReplyDNS.question(q) else { return nil }
        return await NetFetch.shared.post(body, to: URL(string: filtered ? "https://dns.quad9.net/dns-query" : "https://dns10.quad9.net/dns-query")!).flatMap { NetReplyDNS.read($0, q.kind) }
    })
}

/// A plain GET over https: no cookies, no cache on disk, no sign-in, nothing that names the person or the app.
private final class NetFetch: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = NetFetch()
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 6; c.timeoutIntervalForResource = 8
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCache = nil; c.urlCredentialStorage = nil
        c.httpAdditionalHeaders = ["User-Agent": "RDAP client", "Accept": "application/rdap+json, application/json"]
        return URLSession(configuration: c)
    }()
    func get(_ url: URL) async -> NetReply {
        guard let (data, r) = try? await session.data(for: URLRequest(url: url), delegate: self), let h = r as? HTTPURLResponse, data.count < 2_000_000 else { return .silent }
        return h.statusCode == 200 ? .ok(data) : h.statusCode == 404 ? .missing : .silent
    }
    /// A DNS question, in the body: an address in a URL would end up in logs.
    func post(_ body: Data, to url: URL) async -> Data? {
        var q = URLRequest(url: url)
        q.httpMethod = "POST"; q.httpBody = body
        for (k, v) in ["Content-Type": "application/dns-message", "Accept": "application/dns-message", "User-Agent": "DNS client"] { q.setValue(v, forHTTPHeaderField: k) }
        guard let (data, r) = try? await session.data(for: q, delegate: self), (r as? HTTPURLResponse)?.statusCode == 200, data.count < 65_536 else { return nil }
        return data
    }
    /// One registry sends on to another (ARIN to RIPE); never to plain http or into this network.
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest) async -> URLRequest? {
        q.url?.scheme == "https" && q.url.flatMap(PublicPlace.url) != nil ? q : nil
    }
}

/// One question to the DNS as this Mac is set up, a VPN's or an encrypted one included.
private enum NetDNS {
    private final class Box { var found: [String] = [], done = false }

    static func ask(_ q: NetQuestion) async -> [String]? {
        await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: wait(q)) } }
    }
    private static func wait(_ q: NetQuestion) -> [String]? {
        let box = Box()
        var ref: DNSServiceRef?
        // The dot at the end: no search domain of this network is added to it.
        let error = DNSServiceQueryRecord(&ref, DNSServiceFlags(kDNSServiceFlagsReturnIntermediates | kDNSServiceFlagsTimeout), 0, q.name + ".", q.kind.rawValue, UInt16(kDNSServiceClass_IN), { _, flags, _, error, _, type, _, size, bytes, _, context in
            let box = Unmanaged<Box>.fromOpaque(context!).takeUnretainedValue()
            guard error == kDNSServiceErr_NoError else { box.done = error == kDNSServiceErr_NoSuchRecord || error == kDNSServiceErr_NoSuchName; return }
            guard let bytes, let kind = NetQuestion.Kind(rawValue: type) else { return }   // a CNAME on the way
            if let s = NetQuestion.text(Data(bytes: bytes, count: Int(size)), kind) { box.found.append(s) }
            if flags & DNSServiceFlags(kDNSServiceFlagsMoreComing) == 0 { box.done = true }
        }, Unmanaged.passUnretained(box).toOpaque())
        guard error == kDNSServiceErr_NoError, let ref else { return nil }
        defer { DNSServiceRefDeallocate(ref) }
        let end = Date().addingTimeInterval(4)
        while !box.done {
            var p = pollfd(fd: DNSServiceRefSockFD(ref), events: Int16(POLLIN), revents: 0)
            let left = end.timeIntervalSinceNow
            guard left > 0, poll(&p, 1, Int32(left * 1000)) > 0, DNSServiceProcessResult(ref) == kDNSServiceErr_NoError else { return box.found.isEmpty ? nil : box.found }
        }
        return box.found
    }
}
