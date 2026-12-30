import Foundation
import Security

// "Check the page" on the card of a copied link: opens the home page of its host, once, and only on a press, since the site then sees
// this Mac's IP address. Never the copied path or query, which may hold a sign-in token. The rules of the reader (Buddy/ReadFetch.swift):
// https only, the usual port, public places only, the same again for every redirect and for the machine that in fact answered; no
// cookies, no scripts, nothing kept. A certificate that is not valid ends it before anything is asked. Tested in Tests/Copy/page.swift.

struct NetPage: Equatable, Sendable {
    enum State: Equatable, Sendable { case open(Int), badCertificate, loop, slow, private_, none }
    var state = State.none
    var title: String?
    var seconds: Double?
    /// The host it ended at.
    var host: String?
    var issuer: String?, until: Date?
    var badCertificate: Bool { state == .badCertificate }

    /// What the card says of it. `site`: the one that was copied.
    func rows(_ site: NetSite, now: Date = Date()) -> [Decoded.Row] {
        func row(_ label: String, _ value: String, words: Bool = false) -> Decoded.Row { .init(label: label, value: value, words: words) }
        let time = seconds.map { L(", \(String(format: "%.1f", $0)) s", ", \(String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",")) giây") } ?? ""
        let how: String = switch state {
        case .open(let n) where n < 400: L("Running", "Đang chạy") + time
        case .open(let n) where n == 401 || n == 403 || n == 429: L("Running, but turned us away (\(n))", "Đang chạy nhưng không cho xem (\(n))")
        case .open(let n) where n < 500: L("Running, but has no home page (\(n))", "Đang chạy nhưng không có trang chủ (\(n))")
        case .open(let n): L("In trouble (error \(n))", "Đang gặp sự cố (lỗi \(n))")
        case .badCertificate: L("Not opened: its certificate is not valid", "Không mở vì chứng chỉ không hợp lệ")
        case .loop: L("Sends on in circles", "Chuyển hướng vòng quanh, không tới đâu")
        case .slow: L("Did not answer in time", "Không trả lời kịp")
        case .private_: L("Not opened: it leads into this network", "Không mở vì trang dẫn vào mạng nội bộ")
        case .none: L("Cannot be opened over https", "Không mở được bằng https")
        }
        var out = [row(L("Page", "Trang"), how, words: true)]
        if case .open(let n) = state, n < 400 { out.append(row(L("Title", "Tiêu đề"), title ?? L("It has none", "Không có"), words: title == nil)) }
        if let host, let ascii = NetNames.ascii(host), NetNames.main(ascii.split(separator: ".")) != site.domain {
            let main = NetNames.main(ascii.split(separator: "."))
            out.append(row(L("Sends on to", "Chuyển tới"), NetNames.twin(main) == nil ? NetNames.shown(main) : main))
        }
        if let until {
            let days = Int((until.timeIntervalSince(now) / 86_400).rounded(.down))
            let left = days < 0 ? L("ran out", "đã hết hạn") : L("\(days) day\(days == 1 ? "" : "s") left", "còn \(days) ngày")
            out.append(row(L("Certificate", "Chứng chỉ"), (issuer.map { $0 + ", " } ?? "") + left, words: true))
        }
        return out
    }

    // MARK: What a page and a certificate say; both are written by strangers

    static func title(_ data: Data, charset: String?) -> String? {
        let low = data.map { (65...90).contains($0) ? $0 + 32 : $0 }
        func find(_ s: String, from: Int) -> Int? {
            let want = Array(s.utf8)
            guard low.count >= want.count, from <= low.count - want.count else { return nil }
            return (from...(low.count - want.count)).first { i in low[i] == want[0] && low[i..<(i + want.count)].elementsEqual(want) }
        }
        guard let tag = find("<title", from: 0), let open = find(">", from: tag) else { return nil }
        let end = min(find("</title", from: open) ?? low.count, open + 1 + 4_000), inside = data[(data.startIndex + open + 1)..<(data.startIndex + end)]
        var name = charset
        if name == nil, let at = find("charset=", from: 0), at < 2_048 {
            name = String(bytes: low[(at + 8)..<min(at + 40, low.count)].drop { $0 == 34 || $0 == 39 }.prefix { ($0 > 47 && $0 < 58) || ($0 > 96 && $0 < 123) || $0 == 45 || $0 == 95 }, encoding: .ascii)
        }
        let kind = name.map { CFStringConvertIANACharSetNameToEncoding($0 as CFString) }.flatMap { $0 == kCFStringEncodingInvalidId ? nil : String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding($0)) }
        let text = kind.flatMap { String(data: inside, encoding: $0) } ?? String(decoding: inside, as: UTF8.self)
        return NetAnswer.clean(entities(text))
    }
    /// &amp; and the numbered ones, once.
    static func entities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let names = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–", "mdash": "—", "hellip": "…", "raquo": "»", "laquo": "«", "middot": "·", "bull": "•", "copy": "©", "reg": "®"]
        var out = "", rest = s[...]
        while let at = rest.firstIndex(of: "&") {
            out += rest[..<at]; rest = rest[rest.index(after: at)...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else { out += "&"; continue }
            let word = rest[..<end]
            let number = word.hasPrefix("#x") || word.hasPrefix("#X") ? UInt32(word.dropFirst(2), radix: 16) : word.hasPrefix("#") ? UInt32(word.dropFirst()) : nil
            if let c = names[String(word)] ?? number.flatMap(Unicode.Scalar.init).map({ String(Character($0)) }) { out += c; rest = rest[rest.index(after: end)...] } else { out += "&" }
        }
        return out + rest
    }
    /// Who signed it, and until when it is good.
    static func read(_ c: SecCertificate) -> (issuer: String?, until: Date?) {
        let all = SecCertificateCopyValues(c, [kSecOIDX509V1IssuerName, kSecOIDX509V1ValidityNotAfter] as CFArray, nil) as? [String: [String: Any]]
        let parts = all?[kSecOIDX509V1IssuerName as String]?[kSecPropertyKeyValue as String] as? [[String: Any]] ?? []
        func part(_ oid: CFString) -> String? { NetAnswer.clean(parts.first { $0[kSecPropertyKeyLabel as String] as? String == oid as String }?[kSecPropertyKeyValue as String]) }
        let until = (all?[kSecOIDX509V1ValidityNotAfter as String]?[kSecPropertyKeyValue as String] as? NSNumber).map { Date(timeIntervalSinceReferenceDate: $0.doubleValue) }
        return (part(kSecOIDOrganizationName) ?? part(kSecOIDCommonName), until)
    }
}

final class NetPageCheck: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// `most`: the title stands near the beginning; the rest is not fetched.
    static let most = 300_000, mostHops = 5
    private let lock = NSLock(), resolves: @Sendable (String) async -> Bool
    private var page = NetPage(), data = Data(), hops = 0, enough = false, ended = false, charset: String?, began = Date()
    private var signed: [String: (issuer: String?, until: Date?)] = [:], done: CheckedContinuation<NetPage, Never>?
    private init(_ resolves: @escaping @Sendable (String) async -> Bool) { self.resolves = resolves }

    /// `host` as it was copied. `through` and `resolves`: a made-up network in the tests.
    static func open(_ host: String, patience: Double = 10, through: [AnyClass]? = nil, resolves: @escaping @Sendable (String) async -> Bool = { await PublicPlace.resolves($0) }) async -> NetPage {
        guard let u = URL(string: "https://\(host)/").flatMap(PublicPlace.url) else { return NetPage(state: .private_) }
        guard await resolves(host) else { return NetPage(state: .private_) }
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = patience; c.timeoutIntervalForResource = patience
        c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.httpCookieAcceptPolicy = .never; c.urlCache = nil; c.urlCredentialStorage = nil
        c.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) PageCheck", "Accept": "text/html,application/xhtml+xml"]
        if let through { c.protocolClasses = through }
        let me = NetPageCheck(resolves), session = URLSession(configuration: c, delegate: me, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        return await withCheckedContinuation { done in
            me.done = done; me.began = Date()
            session.dataTask(with: u).resume()
        }
    }

    private func stop(_ t: URLSessionTask, _ state: NetPage.State) { lock.withLock { page.state = state; ended = true }; t.cancel() }

    func urlSession(_ s: URLSession, task t: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler go: @escaping (URLRequest?) -> Void) {
        let n = lock.withLock { hops += 1; return hops }
        guard n <= Self.mostHops else { stop(t, .loop); return go(nil) }
        guard let u = q.url.flatMap(PublicPlace.url), let host = u.host else { stop(t, .private_); return go(nil) }
        Task {
            guard await self.resolves(host) else { self.stop(t, .private_); return go(nil) }
            var next = q
            next.url = u; next.setValue(nil, forHTTPHeaderField: "Referer")
            go(next)
        }
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive r: URLResponse, completionHandler go: @escaping (URLSession.ResponseDisposition) -> Void) {
        let read = lock.withLock { () -> Bool in
            page.state = .open((r as? HTTPURLResponse)?.statusCode ?? 0); page.seconds = Date().timeIntervalSince(began); page.host = r.url?.host?.lowercased()
            charset = r.textEncodingName
            enough = true
            return r.mimeType?.lowercased().contains("html") == true
        }
        go(read ? .allow : .cancel)
    }
    func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) {
        let full = lock.withLock { () -> Bool in
            let from = max(0, data.count - 8)
            data.append(d.prefix(Self.most - min(data.count, Self.most)))
            return data.count >= Self.most || data[(data.startIndex + from)...].range(of: Data("</title".utf8)) != nil
        }
        if full { t.cancel() }
    }
    /// Who really answered: a name can point elsewhere between the look and the request. Then nothing of it is shown.
    func urlSession(_ s: URLSession, task: URLSessionTask, didFinishCollecting m: URLSessionTaskMetrics) {
        if m.transactionMetrics.contains(where: { !$0.isProxyConnection && ($0.remoteAddress.map { !PublicPlace.name($0) } ?? false) }) { lock.withLock { page = NetPage(state: .private_); ended = true } }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
        let (p, c) = lock.withLock { () -> (NetPage, CheckedContinuation<NetPage, Never>?) in
            defer { done = nil }
            if !ended, !enough { page.state = (e as? URLError)?.code == .timedOut ? .slow : (e as? URLError)?.code == .httpTooManyRedirects ? .loop : .none }
            if case .open = page.state {
                page.title = NetPage.title(data, charset: charset)
                if let c = page.host.flatMap({ signed[$0] }) { (page.issuer, page.until) = c }
            }
            return (page, done)
        }
        c?.resume(returning: p)
    }
    /// The certificate is looked at first; one that is not valid gets no request. Nobody's password or certificate is ever offered.
    func urlSession(_ s: URLSession, task t: URLSessionTask, didReceive c: URLAuthenticationChallenge, completionHandler go: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard c.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust, let trust = c.protectionSpace.serverTrust else { return go(.rejectProtectionSpace, nil) }
        let seen = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first.map(NetPage.read)
        let good = SecTrustEvaluateWithError(trust, nil), host = c.protectionSpace.host.lowercased()
        lock.withLock { signed[host] = seen; if !good { page.issuer = seen?.issuer; page.until = seen?.until; page.host = host } }
        guard good else { stop(t, .badCertificate); return go(.cancelAuthenticationChallenge, nil) }
        go(.useCredential, URLCredential(trust: trust))
    }
}
