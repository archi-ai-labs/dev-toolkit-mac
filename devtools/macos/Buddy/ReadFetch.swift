import Foundation

// Gets one page for the reader. What the address says is never trusted: only https, only the usual port, only public places, and
// the same again for every redirect and for the machine that in fact answered. No cookies, no cache, no sign-in, no name of the
// person or the app; a limit on size and time. Nothing is written down. The rules are pure; tested in Tests/Reader.

enum PublicPlace {
    /// The address to ask, or nil. Plain http is asked over https.
    static func url(_ u: URL) -> URL? {
        guard var c = URLComponents(url: u, resolvingAgainstBaseURL: true), let k = c.scheme?.lowercased(), k == "https" || k == "http", c.user == nil, c.password == nil,
              c.port == nil || c.port == 443 || k == "http" && c.port == 80, let host = c.host?.lowercased(), name(host) else { return nil }
        c.scheme = "https"; c.port = nil
        return c.url
    }
    /// Not a name of this Mac or of the network at home. Numbers are looked at as numbers, however they are written.
    static func name(_ h: String) -> Bool {
        let host = h.trimmingCharacters(in: CharacterSet(charactersIn: "[].")), last = host.split(separator: ".").last.map(String.init) ?? ""
        if host.contains(":") { var a = in6_addr(); return inet_pton(AF_INET6, host.split(separator: "%").first.map(String.init) ?? "", &a) == 1 && open(a) }
        var v4 = in_addr()
        if inet_aton(host, &v4) != 0 { return open(UInt32(bigEndian: v4.s_addr)) }   // 127.1, 0x7f000001 and 2130706433 too
        guard host.contains("."), !["localhost", "local", "internal", "lan", "home", "arpa", "localdomain", "intranet", "corp", "test", "onion"].contains(last) else { return false }
        return host.utf8.count < 254
    }
    static func open(_ ip: UInt32) -> Bool {
        func within(_ a: UInt32, _ bits: UInt32) -> Bool { ip >> (32 - bits) == a >> (32 - bits) }
        // 198.18/15 stays open: VPN apps answer names with it.
        return ![(0, 8), (0x0A00_0000, 8), (0x6440_0000, 10), (0x7F00_0000, 8), (0xA9FE_0000, 16), (0xAC10_0000, 12), (0xC000_0000, 24), (0xC0A8_0000, 16), (0xE000_0000, 3)].contains { within($0.0, $0.1) }
    }
    static func open(_ a: in6_addr) -> Bool {
        let b = withUnsafeBytes(of: a) { Array($0) }
        func v4(_ i: Int) -> UInt32 { b[i..<(i + 4)].reduce(0) { $0 << 8 | UInt32($1) } }
        if b[0..<10].allSatisfy({ $0 == 0 }) { return b[10] == 0xFF && b[11] == 0xFF && open(v4(12)) }   // ::, ::1, an old address in new clothes
        if b[0] == 0, b[1] == 0x64, b[2] == 0xFF, b[3] == 0x9B { return b[4..<12].allSatisfy { $0 == 0 } && open(v4(12)) }
        if b[0] == 0x20, b[1] == 0x02 { return open(v4(2)) }
        return b[0] >> 5 == 1   // 2000::/3, the public ones
    }
    /// Every machine the name stands for is a public one. One that cannot be found is said by the request itself.
    static func resolves(_ host: String) async -> Bool {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
                hints.ai_socktype = SOCK_STREAM
                guard getaddrinfo(host, "443", &hints, &list) == 0 else { done.resume(returning: true); return }
                defer { freeaddrinfo(list) }
                var ok = true, at = list
                while let a = at?.pointee {
                    if a.ai_family == AF_INET { ok = ok && a.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { open(UInt32(bigEndian: $0.pointee.sin_addr.s_addr)) } }
                    else if a.ai_family == AF_INET6 { ok = ok && a.ai_addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { open($0.pointee.sin6_addr) } }
                    at = a.ai_next
                }
                done.resume(returning: ok)
            }
        }
    }
}

final class ReadFetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = ReadFetch()
    static let mostPage = 4_000_000, mostPicture = 6_000_000, mostHops = 5
    struct Page: Sendable { var data: Data, charset: String?, url: URL }
    enum Got: Sendable { case ok(Page), refused, offline }

    private struct Job { var data = Data(), most: Int, picture: Bool, hops = 0, bad = false, done: CheckedContinuation<Got, Never> }
    private var jobs: [Int: Job] = [:]
    private let lock = NSLock()
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8; c.timeoutIntervalForResource = 15
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCache = nil; c.urlCredentialStorage = nil
        c.httpMaximumConnectionsPerHost = 4
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) FeedReader"]   // as for the feeds: nothing about the person or the app
        return URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }()

    /// `ahead`: nobody asked for it yet, so not where data is dear.
    func get(_ link: URL, picture: Bool = false, ahead: Bool = false) async -> Got {
        guard let u = PublicPlace.url(link), let host = u.host, await PublicPlace.resolves(host) else { return .refused }
        var q = URLRequest(url: u)
        q.setValue(picture ? "image/webp,image/*;q=0.8" : "text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        if ahead || picture { q.allowsConstrainedNetworkAccess = false }
        let t = session.dataTask(with: q)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                lock.withLock { jobs[t.taskIdentifier] = Job(most: picture ? Self.mostPicture : Self.mostPage, picture: picture, done: done) }
                t.resume()
            }
        } onCancel: { t.cancel() }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler go: @escaping (URLRequest?) -> Void) {
        let hops = lock.withLock { () -> Int in jobs[task.taskIdentifier]?.hops += 1; return jobs[task.taskIdentifier]?.hops ?? 99 }
        guard hops <= Self.mostHops, let u = q.url.flatMap(PublicPlace.url), let host = u.host else { refuse(task); return go(nil) }
        Task {
            guard await PublicPlace.resolves(host) else { self.refuse(task); return go(nil) }
            var n = q; n.url = u; n.setValue(nil, forHTTPHeaderField: "Referer")
            go(n)
        }
    }
    private func refuse(_ t: URLSessionTask) { lock.withLock { jobs[t.taskIdentifier]?.bad = true }; t.cancel() }

    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive r: URLResponse, completionHandler go: @escaping (URLSession.ResponseDisposition) -> Void) {
        let ok = lock.withLock { () -> Bool in
            guard let j = jobs[t.taskIdentifier], let h = r as? HTTPURLResponse else { return false }
            let kind = r.mimeType?.lowercased() ?? ""
            let fits = h.statusCode == 200 && r.expectedContentLength <= Int64(j.most) && (j.picture ? (kind.hasPrefix("image/") && !kind.contains("svg") || kind == "application/octet-stream") : kind.contains("html"))
            if !fits { jobs[t.taskIdentifier]?.bad = h.statusCode < 500 }
            return fits
        }
        go(ok ? .allow : .cancel)
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) {
        let over = lock.withLock { () -> Bool in
            jobs[t.taskIdentifier]?.data.append(d)
            guard let j = jobs[t.taskIdentifier], j.data.count > j.most else { return false }
            jobs[t.taskIdentifier]?.bad = true; return true
        }
        if over { t.cancel() }
    }
    /// Who really answered. A name can point elsewhere between the look and the request; then what came is thrown away.
    func urlSession(_ s: URLSession, task: URLSessionTask, didFinishCollecting m: URLSessionTaskMetrics) {
        let bad = m.transactionMetrics.contains { !$0.isProxyConnection && ($0.remoteAddress.map { !PublicPlace.name($0) } ?? false) }
        if bad { lock.withLock { jobs[task.taskIdentifier]?.bad = true } }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        guard let j = lock.withLock({ jobs.removeValue(forKey: task.taskIdentifier) }) else { return }
        if j.bad { return j.done.resume(returning: .refused) }
        guard e == nil, let u = task.response?.url else { return j.done.resume(returning: .offline) }
        j.done.resume(returning: .ok(Page(data: j.data, charset: task.response?.textEncodingName, url: u)))
    }
    /// No password, no certificate of the person is ever offered.
    func urlSession(_ s: URLSession, task: URLSessionTask, didReceive c: URLAuthenticationChallenge, completionHandler go: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        c.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust ? go(.performDefaultHandling, nil) : go(.cancelAuthenticationChallenge, nil)
    }
}
