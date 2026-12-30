import Foundation
import dnssd

// Asks about a `NetAsk`, and only about that: the DNS this Mac uses, and the registry that is in charge of it (RDAP: free, public,
// no key). Which registry that is comes from IANA's list, fetched without saying what it is for. The link itself is never opened.
// Answers stay in memory only.

enum NetReply: Sendable { case ok(Data), missing, silent }
struct NetQuestion: Hashable, Sendable {
    enum Kind: UInt16, Sendable { case a = 1, name = 12, aaaa = 28 }
    var name: String, kind: Kind
}
/// The two ways out; tests put made-up answers here.
struct NetWires: Sendable {
    var get: @Sendable (URL) async -> NetReply
    /// nil: no answer. Empty: there is none.
    var dns: @Sendable (NetQuestion) async -> [String]?
}

@MainActor
final class NetLookup {
    static let keep: TimeInterval = 3600, keepList: TimeInterval = 86_400, most = 60, perMinute = 10
    let wires: NetWires, patience: Double, clock: () -> TimeInterval
    private var known: [NetAsk: (facts: NetFacts, at: TimeInterval)] = [:]
    private var lists: [String: (data: Data, at: TimeInterval)] = [:]
    private var running: [NetAsk: Task<NetFacts, Never>] = [:]
    private var byItself: [TimeInterval] = []

    init(wires: NetWires = .real, patience: Double = 5, clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.wires = wires; self.patience = patience; self.clock = clock
    }

    /// Answered within the hour: nothing is asked again.
    func remembered(_ ask: NetAsk) -> NetFacts? { known[ask].flatMap { clock() - $0.at < Self.keep ? $0.facts : nil } }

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
        let task = Task { await self.fetch(ask) }
        running[ask] = task
        let f = await task.value
        running[ask] = nil
        if f.registry != .quiet, f.dns {   // half an answer is asked for again next time
            if known.count >= Self.most, let oldest = known.min(by: { $0.value.at < $1.value.at })?.key { known[oldest] = nil }
            known[ask] = (f, clock())
        }
        return f
    }

    private func fetch(_ ask: NetAsk) async -> NetFacts {
        let wires = wires
        async let names: [String]? = Self.within(patience) {
            switch ask {
            case .address(let a):
                guard let one = IPAddress.parse(a) else { return nil }
                return await wires.dns(.init(name: one.reverse, kind: .name))
            case .domain(let d):
                let four = await wires.dns(.init(name: d, kind: .a))
                return four?.isEmpty == false ? four : await wires.dns(.init(name: d, kind: .aaaa)) ?? four
            }
        } ?? nil
        var f = await registry(ask)
        let said = await names
        f.dns = said != nil
        switch ask {
        case .address: f.name = said?.first.flatMap(Self.host)
        case .domain: f.address = said?.sorted().first
        }
        return f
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
    static let real = NetWires(get: { await NetFetch.shared.get($0) }, dns: { await NetDNS.ask($0) })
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
            if let s = NetDNS.text(Data(bytes: bytes, count: Int(size)), kind) { box.found.append(s) }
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
    static func text(_ d: Data, _ kind: NetQuestion.Kind) -> String? {
        switch kind {
        case .a: return d.count == 4 ? IPAddress.text(d.reduce(0) { $0 << 8 | UInt128($1) }, false) : nil
        case .aaaa: return d.count == 16 ? IPAddress.text(d.reduce(0) { $0 << 8 | UInt128($1) }, true) : nil
        case .name:
            var out: [String] = [], b = [UInt8](d)[...]
            while let n = b.popFirst(), n > 0 {
                guard n < 64, b.count >= Int(n), let s = String(bytes: b.prefix(Int(n)), encoding: .utf8) else { return nil }
                out.append(s); b = b.dropFirst(Int(n))
            }
            return out.joined(separator: ".")
        }
    }
}
