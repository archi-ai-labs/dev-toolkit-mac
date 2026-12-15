import AppKit

/// New versions of the downloaded app. A copy built from source is updated with git and never asks GitHub.
///
/// Once a day, when the panel reads Settings, the list of releases is fetched from GitHub; nothing about this Mac is sent.
/// Updating opens Terminal on the same one-line installer as the first install, so the user sees what runs.
enum Release {
    static let repo = "archi-ai-labs/dev-toolkit-mac"
    static let installCommand = "curl -fsSL https://raw.githubusercontent.com/\(repo)/main/get.sh | zsh"
    private static let checkedKey = "updateCheckedAt", latestKey = "updateLatest"

    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Which source this copy was built from and when, so two builds of one version can be told apart.
    static var commit: String { Bundle.main.object(forInfoDictionaryKey: "DevToolsCommit") as? String ?? "" }
    static var built: String { Bundle.main.object(forInfoDictionaryKey: "DevToolsBuilt") as? String ?? "" }

    /// The version to offer, nil when this one is the newest known.
    static var update: String? {
        guard NowClient.bundled, let v = UserDefaults.standard.string(forKey: latestKey), isNewer(v, than: current) else { return nil }
        return v
    }

    static func checkDaily() {
        let defaults = UserDefaults.standard
        guard NowClient.bundled, !AppControl.isTestCopy,
              Date().timeIntervalSince1970 - defaults.double(forKey: checkedKey) > 86_400,
              let url = URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=30") else { return }
        defaults.set(Date().timeIntervalSince1970, forKey: checkedKey)   // also when offline: the next try is tomorrow
        URLSession.shared.dataTask(with: url) { data, _, _ in
            if let data, let v = latest(in: data) { defaults.set(v, forKey: latestKey) }
        }.resume()
    }

    /// The newest `devtools--v*` release that has a download. The repository also tags NOW (`v*`) and its plugin.
    static func latest(in data: Data) -> String? {
        let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        return list.compactMap { r -> String? in
            guard let tag = r["tag_name"] as? String, tag.hasPrefix("devtools--v"),
                  r["draft"] as? Bool != true, r["prerelease"] as? Bool != true,
                  (r["assets"] as? [[String: Any]] ?? []).contains(where: { ($0["name"] as? String)?.hasSuffix(".zip") == true }) else { return nil }
            return String(tag.dropFirst("devtools--v".count))
        }.max { isNewer($1, than: $0) }
    }

    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }

    static func runInstaller() -> Bool {
        guard let term = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return false }
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("dev-tools-update.command")
        let body = "#!/bin/zsh -l\nclear\necho '$ \(installCommand)'\n\(installCommand)\nexec zsh -l\n"
        guard (try? body.write(to: script, atomically: true, encoding: .utf8)) != nil,
              (try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)) != nil else { return false }
        NSWorkspace.shared.open([script], withApplicationAt: term, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
