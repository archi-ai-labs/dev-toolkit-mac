import Foundation

// What a real page may not fetch when it is shown inside the reader (ReadSite.swift). Two short lists of our own, as WebKit takes
// them: places at home, and the best-known ad and tracking servers. Pure; tested in Tests/Reader.
//
// What this does not do: WebKit looks at the address a page asks for, not at the machine behind it. A public name that points to a
// private address passes here, for anything but the page itself, which ReadSite looks up first.

enum ReadRules {
    /// This Mac and the network around it, by name or number, whatever asks: pictures, scripts, frames, sockets.
    /// WebKit writes every address in one form first, so 127.1 and 0x7f000001 arrive as 127.0.0.1. Papers do not use bare numbers.
    static let home = ["^[a-z]+://[0-9.]+[:/]", "^[a-z]+://\\[", "^[a-z]+://[^/]*@", "^[a-z]+://[^./:]+\\.?[:/]"]
        + ["localhost", "local", "internal", "lan", "home", "arpa", "localdomain", "intranet", "corp", "test", "onion"].map { "^[a-z]+://[^/:]+\\.\($0)\\.?[:/]" }
    /// Ads and counting only. Nothing here belongs to a paper's own door: no sign-in, no payment, no reader wall.
    static let ads = ["doubleclick.net", "googlesyndication.com", "googletagmanager.com", "googletagservices.com", "google-analytics.com", "2mdn.net", "amazon-adsystem.com", "adnxs.com", "criteo.com", "criteo.net",
                      "taboola.com", "outbrain.com", "scorecardresearch.com", "chartbeat.com", "facebook.net", "rubiconproject.com", "pubmatic.com", "openx.net", "casalemedia.com", "moatads.com", "hotjar.com",
                      "quantserve.com", "teads.tv", "adsrvr.org", "smartadserver.com", "mgid.com", "admicro.vn", "adtima.vn", "eclick.vn"]
    static let json: String = {
        let block = ["type": "block"]
        let rules = home.map { ["trigger": ["url-filter": $0], "action": block] as [String: Any] }
            + ads.map { ["trigger": ["url-filter": "^[a-z]+://([^/:]+\\.)?\($0.replacingOccurrences(of: ".", with: "\\."))[:/]", "load-type": ["third-party"]] as [String: Any], "action": block] }
        return String(decoding: (try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys])) ?? Data(), as: UTF8.self)
    }()
    /// Changes with the rules, so an older compiled list is never used.
    static var name: String { "reader-\(json.utf8.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) })" }
}
