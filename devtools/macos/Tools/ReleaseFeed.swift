import Foundation

/// Reads GitHub's list of releases. No app state in here, so Tests/Release can run it alone.
enum ReleaseFeed {
    struct Item: Equatable {
        var version: String
        /// One line for the notification, by language. Empty when the release does not carry one.
        var summary: [String: String] = [:]
    }

    /// The newest `devtools--v*` release that has a download. The repository also tags NOW (`v*`) and its plugin.
    static func latest(in data: Data) -> Item? {
        let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        return list.compactMap { r -> Item? in
            guard let tag = r["tag_name"] as? String, tag.hasPrefix("devtools--v"),
                  r["draft"] as? Bool != true, r["prerelease"] as? Bool != true,
                  (r["assets"] as? [[String: Any]] ?? []).contains(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true }) else { return nil }
            return Item(version: String(tag.dropFirst("devtools--v".count)), summary: summary(in: r["body"] as? String ?? ""))
        }.max { isNewer($1.version, than: $0.version) }
    }

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    /// The notes carry the line as comments GitHub does not show: `<!-- summary en: … -->` and `<!-- summary vi: … -->`.
    static func summary(in notes: String) -> [String: String] {
        var out: [String: String] = [:]
        for m in notes.matches(of: #/<!-- summary (en|vi): (.+?) -->/#) { out[String(m.1)] = String(m.2.prefix(180)) }
        return out
    }
}
