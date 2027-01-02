import Foundation

/// Reads GitHub's list of releases. No app state in here, so Tests/Release can run it alone.
enum ReleaseFeed {
    struct Item: Equatable {
        var version: String
        /// One line for the notification, by language. Empty when the release does not carry one.
        var summary: [String: String] = [:]
        /// Bytes of the download, 0 when GitHub does not say.
        var size = 0
    }

    /// What came back when GitHub was asked. "Newest" may be said only after `.list`.
    enum Answer: Equatable {
        case list([Item])
        /// "network", "limit" (too many questions from this address, with the time it ends), "refused" or "unread".
        case failed(String, until: Date? = nil)
    }
    static func answer(_ data: Data?, status: Int, remaining: String? = nil, reset: String? = nil) -> Answer {
        switch status {
        case 0: return .failed("network")
        case 200:
            let found = data.map(items) ?? []
            return found.isEmpty ? .failed("unread") : .list(found)
        default:
            guard status == 429 || status == 403 && remaining == "0" else { return .failed("refused") }
            return .failed("limit", until: reset.flatMap(Double.init).map { Date(timeIntervalSince1970: $0) })
        }
    }

    /// The newest `devtools--v*` release that has a download. The repository also tags NOW (`v*`) and its plugin.
    static func latest(in data: Data) -> Item? { newest(items(in: data)) }
    static func newest(_ items: [Item]) -> Item? { items.max { isNewer($1.version, than: $0.version) } }
    static func items(in data: Data) -> [Item] {
        let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        return list.compactMap { r -> Item? in
            guard let tag = r["tag_name"] as? String, tag.hasPrefix("devtools--v"),
                  r["draft"] as? Bool != true, r["prerelease"] as? Bool != true,
                  case let zips = (r["assets"] as? [[String: Any]] ?? []).filter({ ($0["name"] as? String)?.hasSuffix(".zip") == true }),
                  let zip = zips.first(where: { ($0["name"] as? String)?.hasPrefix("Dev-Buddy-") == true }) ?? zips.first else { return nil }
            return Item(version: String(tag.dropFirst("devtools--v".count)), summary: summary(in: r["body"] as? String ?? ""), size: zip["size"] as? Int ?? 0)
        }
    }

    /// The same out of the feed of GitHub's website, asked when the list is refused: it has no limit of questions an hour. It knows
    /// neither the line that says what is new nor the size, and does not tell a prerelease apart (this project makes none).
    static func website(_ data: Data) -> [Item] {
        String(decoding: data, as: UTF8.self).matches(of: #/href="[^"]*/releases/tag/devtools--v([0-9.]+)"/#).map { Item(version: String($0.1)) }
    }
    /// What the last answer knew about this version stays when the new one comes without it.
    static func filled(_ new: Item, summary: [String: String], size: Int) -> Item {
        Item(version: new.version, summary: new.summary.isEmpty ? summary : new.summary, size: new.size == 0 ? size : new.size)
    }

    /// The version that just replaced an older one, to say so once. `last` is the version that was open before; copies up to
    /// 1.38 did not note it, but a daily check shows that one was here. A first install has neither.
    static func landed(on current: String, last: String?, checkedBefore: Bool) -> Bool {
        last.map { isNewer(current, than: $0) } ?? checkedBefore
    }
    /// get.sh's word that a version was taken back: "1.39.0 open".
    static func takenBack(_ note: String) -> (version: String, why: String)? {
        let w = note.split(whereSeparator: \.isWhitespace).map(String.init)
        return w.count == 2 ? (w[0], w[1]) : nil
    }

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// The notes carry the line as comments GitHub does not show: `<!-- summary en: … -->` and `<!-- summary vi: … -->`.
    static func summary(in notes: String) -> [String: String] {
        var out: [String: String] = [:]
        for m in notes.matches(of: #/<!-- summary (en|vi): (.+?) -->/#) { out[String(m.1)] = String(m.2.prefix(180)) }
        return out
    }
}
