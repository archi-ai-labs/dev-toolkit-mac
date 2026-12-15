import Foundation

/// The Vault's public side: values that need no hiding (public keys, wallet addresses, account ids).
/// Kept in a plain JSON file, not the Keychain, so the page can show them and Copy needs no Touch ID.
/// Separate from VaultStore on purpose: key choosers (translation, AI port) read only the Keychain catalog,
/// so a public entry is never offered as an API key. Names follow VaultName and are unique across both sides.
struct PublicEntry: Codable, Equatable {
    var name: String
    var value: String
    var note: String
    /// Seconds since 1970.
    var modified: Double
}

enum PublicVault {
    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dev Tools", isDirectory: true)
        return dir.appendingPathComponent("public-vault.json")
    }

    private static var cache: [PublicEntry]?
    private static let gate = NSLock()

    static func all() -> [PublicEntry] {
        gate.lock(); defer { gate.unlock() }
        if let cache { return cache }
        let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([PublicEntry].self, from: $0) } ?? []
        cache = loaded
        return loaded
    }

    static func find(_ name: String) -> PublicEntry? { all().first { $0.name == name } }

    /// Adds or replaces by name. False when the file can't be written (nothing changes then).
    @discardableResult
    static func upsert(_ entry: PublicEntry) -> Bool { write(upserting(all(), entry)) }

    @discardableResult
    static func remove(_ name: String) -> Bool { write(all().filter { $0.name != name }) }

    private static func write(_ list: [PublicEntry]) -> Bool {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try enc.encode(list).write(to: fileURL, options: .atomic)
        } catch { return false }
        gate.lock(); cache = list; gate.unlock()
        return true
    }

    // MARK: Pure rules (tested)

    /// `list` with `entry` added, or replacing the entry of the same name in place.
    static func upserting(_ list: [PublicEntry], _ entry: PublicEntry) -> [PublicEntry] {
        guard let i = list.firstIndex(where: { $0.name == entry.name }) else { return list + [entry] }
        var out = list
        out[i] = entry
        return out
    }

    /// A value that looks like a secret, so saving it in the open deserves a second thought:
    /// a private key block, a known secret-key prefix, or a name that says so.
    static func looksSecret(name: String, value: String) -> Bool {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.contains("PRIVATE KEY") { return true }
        let prefixes = ["sk-", "sk_live_", "sk_test_", "ghp_", "gho_", "github_pat_", "xoxb-", "xoxp-", "AKIA", "glpat-"]
        if prefixes.contains(where: { v.hasPrefix($0) }) { return true }
        let n = name.uppercased()
        return ["SECRET", "PASSWORD", "PASSWD", "PRIVATE", "TOKEN", "MNEMONIC", "SEED"].contains { n.contains($0) }
    }
}
