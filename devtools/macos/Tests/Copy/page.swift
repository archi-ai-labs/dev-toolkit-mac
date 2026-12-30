import Foundation

// "Check the page" (Clip/NetPage.swift) against a made-up web: nothing touches the network.

/// Answers by host; a request for anything else fails the test.
private final class Web: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var asked: [URLRequest] = []
    static let lock = NSLock()
    override class func canInit(with r: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    private var gone = false
    override func stopLoading() { Self.lock.withLock { gone = true } }
    override func startLoading() {
        Self.lock.withLock { Self.asked.append(request) }
        let url = request.url!
        func say(_ code: Int, _ head: [String: String] = ["Content-Type": "text/html; charset=utf-8"]) -> HTTPURLResponse { HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: head)! }
        func page(_ body: Data, _ code: Int = 200, _ kind: String = "text/html; charset=utf-8") {
            client?.urlProtocol(self, didReceive: say(code, ["Content-Type": kind]), cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body); client?.urlProtocolDidFinishLoading(self)
        }
        func on(_ to: String) {
            let r = say(302, ["Location": to]), next = URL(string: to, relativeTo: url)!.absoluteURL
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: next), redirectResponse: r)
            client?.urlProtocolDidFinishLoading(self)
        }
        switch url.host! {
        case "good.example.com": page(Data("<html><HEAD><Title lang=en>\n Tin &amp; B&#225;o </Title>".utf8))
        case "hostile.example.com": page(Data("<title>Safe\u{202E}\u{200B}\u{1b}[31m\u{0}\n&#x202E;&#27;&lt;script&gt;alert(1)&lt;/script&gt;\(String(repeating: "A", count: 9_000))</title>".utf8))
        case "loop.example.com": on("https://loop.example.com/again")
        case "inside.example.com": on("https://192.168.1.1/admin")
        case "name-inside.example.com": on("https://private-name.example.com/")
        case "local.example.com": on("https://printer.local/")
        case "port.example.com": on("https://good.example.com:8443/")
        case "plain.example.com": on("http://moved.example.net/")
        case "moved.example.net": page(Data("<title>Moved</title>".utf8))
        case "error.example.com": page(Data("<title>Oops</title>".utf8), 503)
        case "picture.example.com": page(Data(repeating: 1, count: 1_000), 200, "image/png")
        case "silent.example.com": break
        case "huge.example.com":
            client?.urlProtocol(self, didReceive: say(200), cacheStoragePolicy: .notAllowed)
            let piece = Data(repeating: 65, count: 100_000)
            for _ in 0..<2_000 where !Self.lock.withLock({ gone }) { client?.urlProtocol(self, didLoad: piece); Self.lock.withLock { Self.sent += piece.count } }
            client?.urlProtocolDidFinishLoading(self)
        default: client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
        }
    }
    nonisolated(unsafe) static var sent = 0
}

@MainActor func pageTests() async {
    func open(_ host: String, patience: Double = 5) async -> NetPage { await NetPageCheck.open(host, patience: patience, through: [Web.self]) { $0 != "private-name.example.com" } }
    func site(_ s: String) -> NetSite { if case .site(let x)? = NetCopy.read(s) { x } else { fatalError(s) } }

    var p = await open("good.example.com")
    check(p.state == .open(200) && p.title == "Tin & Báo" && p.host == "good.example.com" && p.seconds != nil, "a page: \(p)")
    check(Web.asked.count == 1 && Web.asked[0].url?.absoluteString == "https://good.example.com/" && Web.asked[0].value(forHTTPHeaderField: "Cookie") == nil && Web.asked[0].httpMethod == "GET", "only the home page, once")
    check(Web.asked.allSatisfy { !($0.allHTTPHeaderFields?.description.lowercased().contains("buddy") ?? false) }, "nothing names the app")
    p = await open("hostile.example.com")
    check((p.title?.count ?? 0) <= 80 && p.title?.unicodeScalars.contains { $0.value < 32 || $0.properties.generalCategory == .format } == false, "a hostile title is one short plain line: \(p.title?.debugDescription ?? "")")
    for (host, state) in [("loop.example.com", NetPage.State.loop), ("inside.example.com", .private_), ("name-inside.example.com", .private_), ("local.example.com", .private_), ("port.example.com", .private_),
                          ("nowhere.example.com", .none), ("127.0.0.1", .private_), ("localhost", .private_), ("10.0.0.1", .private_), ("private-name.example.com", .private_)] {
        p = await open(host); check(p.state == state && p.title == nil, "\(host): \(p.state)")
    }
    check(!Web.asked.contains { ["192.168.1.1", "printer.local", "private-name.example.com", "127.0.0.1", "localhost", "10.0.0.1"].contains($0.url?.host ?? "") }, "nothing in this network was asked")
    check(Web.asked.filter { $0.url?.host == "loop.example.com" }.count == NetPageCheck.mostHops + 1, "a loop ends")
    p = await open("plain.example.com")
    check(p.host == "moved.example.net" && p.title == "Moved" && Web.asked.last?.url?.scheme == "https", "sent on to http: asked over https")
    check(p.rows(site("https://plain.example.com/x")).contains { $0.label == "Sends on to" && $0.value == "example.net" }, "it says where it ended")
    p = await open("error.example.com"); check(p.state == .open(503) && p.rows(site("https://error.example.com")).count == 1, "an error page's title is not shown")
    p = await open("picture.example.com"); check(p.state == .open(200) && p.title == nil, "no page")
    let began = Date()
    p = await open("silent.example.com", patience: 0.5); check(p.state == .slow && Date().timeIntervalSince(began) < 4, "too slow: \(p.state)")
    p = await open("huge.example.com"); check(p.state == .open(200) && p.title == nil, "a page without an end: \(p.state)")

    // MARK: Titles
    func title(_ s: String, _ c: String? = nil) -> String? { NetPage.title(Data(s.utf8), charset: c) }
    check(title("") == nil && title("<title") == nil && title("<title>") == nil && title("<title></title>") == nil && title("no") == nil && title("<title>Open") == "Open", "odd titles")
    check(NetPage.title(Data([60, 116, 105, 116, 108, 101, 62, 0xE9, 60, 47, 116, 105, 116, 108, 101, 62]), charset: "iso-8859-1") == "é", "another alphabet")
    check(NetPage.title(Data(#"<meta charset="windows-1252"><title>"#.utf8) + [0xE9] + Data("</title>".utf8), charset: nil) == "é" && title("<title>ok</title>", "no-such-set") == "ok", "a charset in the page, and a made-up one")
    check(NetPage.entities("&amp;lt; &#0; &#xD800; &#99999999999; &nope; & &") == "&lt; \u{0} &#xD800; &#99999999999; &nope; & &", "entities: \(NetPage.entities("&amp;lt; &#0; &#xD800; &#99999999999; &nope; & &").debugDescription)")

    // MARK: A certificate, made with openssl for this test; its issuer's name is hostile
    if let d = Data(base64Encoded: certificate), let c = SecCertificateCreateWithData(nil, d as CFData) {
        let r = NetPage.read(c)
        check(r.issuer?.hasPrefix("Made Up") == true && r.issuer?.unicodeScalars.contains { $0.properties.generalCategory == .format || $0.value < 32 } == false && r.until != nil, "its issuer and its end: \(r)")
        var page = NetPage(state: .open(200), title: "T", seconds: 0.42, host: "example.com", issuer: r.issuer, until: Date().addingTimeInterval(62.5 * 86_400))
        check(page.rows(site("https://example.com")).last?.value.hasSuffix("62 days left") == true && page.rows(site("https://example.com")).first?.value == "Running, 0.4 s", "in words: \(page.rows(site("https://example.com")))")
        page.until = Date().addingTimeInterval(-86_400); check(page.rows(site("https://example.com")).last?.value.hasSuffix("ran out") == true, "ran out")
    } else { check(false, "the test's certificate") }
}
private let certificate = "MIIBnjCCAUSgAwIBAgIUUQXVWgCrGaTub+SB1KA+7dGcerswCgYIKoZIzj0EAwIwNTEUMBIGA1UEAwwLZXhhbXBsZS5jb20xHTAbBgNVBAoMFE1hZGUgVXDigK4gQXV0aG9yaXR5MB4XDTI2MTIzMDA0NDY1NVoXDTM2MTIyNzA0NDY1NVowNTEUMBIGA1UEAwwLZXhhbXBsZS5jb20xHTAbBgNVBAoMFE1hZGUgVXDigK4gQXV0aG9yaXR5MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAELDpQPTASHYaJzcvu8cmz6VZLsQLr/MOMLTx9IlBrgkmP3eE5ZlYT30Y2UCDixAVACqOFQg1GgTANk5rXqM42HKMyMDAwHQYDVR0OBBYEFMHLfxTOnpLEU2XQz22qYLQCflxlMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwIDSAAwRQIgUlrUVXwih4KTdHDr9SMEQkeJ08JWcmQJ4k7fPKMZ0G8CIQDUjqazvpshwJF6jtOZhdffvnWXGPpgJDds6BSD8ULDJQ=="
