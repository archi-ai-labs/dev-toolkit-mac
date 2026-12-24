import Foundation
import SQLite3

/// ~/Library/Application Support/Dev Tools/health.sqlite: one row per reading (JSON) plus a small state table
/// (each process's bytes written at the last reading, and which alerts were sent when). Nothing leaves the Mac.
final class HealthStore {
    static var directory: URL { SupportFolder.url }
    static var dbURL: URL { directory.appendingPathComponent("health.sqlite") }
    static var configURL: URL { directory.appendingPathComponent("mac-health.json") }

    private var db: OpaquePointer?
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init?(url: URL = HealthStore.dbURL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 3000)   // the app may be reading while the agent writes
        exec("""
            CREATE TABLE IF NOT EXISTS samples (ts REAL PRIMARY KEY, data TEXT NOT NULL);
            CREATE TABLE IF NOT EXISTS state (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            """)
    }
    deinit { sqlite3_close(db) }

    @discardableResult private func exec(_ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }

    private func step(_ sql: String, _ bind: [Any], each: ((OpaquePointer) -> Void)? = nil) -> Bool {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK, let st else { return false }
        defer { sqlite3_finalize(st) }
        for (i, v) in bind.enumerated() {
            switch v {
            case let d as Double: sqlite3_bind_double(st, Int32(i + 1), d)
            case let s as String: sqlite3_bind_text(st, Int32(i + 1), s, -1, Self.transient)
            default: break
            }
        }
        while true {
            let r = sqlite3_step(st)
            if r == SQLITE_ROW { each?(st); continue }
            return r == SQLITE_DONE
        }
    }

    func add(_ s: HealthSample) -> Bool {
        guard let d = try? JSONEncoder().encode(s), let json = String(data: d, encoding: .utf8) else { return false }
        return step("INSERT OR REPLACE INTO samples (ts, data) VALUES (?, ?)", [s.ts, json])
    }

    /// Readings since `since` (seconds since 1970), oldest first.
    func samples(since: Double) -> [HealthSample] {
        var out: [HealthSample] = []
        let dec = JSONDecoder()
        _ = step("SELECT data FROM samples WHERE ts >= ? ORDER BY ts", [since]) { st in
            if let c = sqlite3_column_text(st, 0), let s = try? dec.decode(HealthSample.self, from: Data(String(cString: c).utf8)) {
                out.append(s)
            }
        }
        return out
    }

    func count(since: Double) -> Int {
        var n = 0
        _ = step("SELECT COUNT(*) FROM samples WHERE ts >= ?", [since]) { n = Int(sqlite3_column_int64($0, 0)) }
        return n
    }

    func state<T: Decodable>(_ key: String, as: T.Type) -> T? {
        var out: T?
        _ = step("SELECT value FROM state WHERE key = ?", [key]) { st in
            if let c = sqlite3_column_text(st, 0) { out = try? JSONDecoder().decode(T.self, from: Data(String(cString: c).utf8)) }
        }
        return out
    }

    func setState<T: Encodable>(_ key: String, _ value: T) {
        guard let d = try? JSONEncoder().encode(value), let json = String(data: d, encoding: .utf8) else { return }
        _ = step("INSERT OR REPLACE INTO state (key, value) VALUES (?, ?)", [key, json])
    }

    /// Readings older than a year go: 96 a day is about 35 000 rows a year.
    func prune(before: Double) { _ = step("DELETE FROM samples WHERE ts < ?", [before]) }

    // MARK: Thresholds file

    static func loadThresholds(_ url: URL = configURL) -> HealthThresholds {
        guard let d = try? Data(contentsOf: url), let t = try? JSONDecoder().decode(HealthThresholds.self, from: d) else {
            return HealthThresholds()
        }
        return t
    }

    /// Reads the limits every colour uses into LiveLimits.now, when the file is new or changed since the last look. True when
    /// they are other than before. Cheap enough for every tick: a look at the date of one file. Main thread.
    @discardableResult static func refreshLive(_ url: URL = configURL) -> Bool {
        var st = stat()
        let at = stat(url.path, &st) == 0 ? Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1e9 : nil
        guard !liveRead || at != liveAt else { return false }
        liveRead = true; liveAt = at
        let new = loadThresholds(url).live
        guard new != LiveLimits.now else { return false }
        LiveLimits.now = new
        return true
    }
    nonisolated(unsafe) private static var liveAt: Double?, liveRead = false

    /// The limits set on the page. A file that could not be read is kept beside it, in case it was edited by hand.
    @discardableResult static func save(_ t: HealthThresholds, to url: URL = configURL) -> Bool {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let new = try? enc.encode(t) else { return false }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let old = try? Data(contentsOf: url), (try? JSONSerialization.jsonObject(with: old)) as? [String: Any] == nil {
            try? old.write(to: url.appendingPathExtension("damaged"))
        }
        return (try? new.write(to: url, options: .atomic)) != nil
    }

    /// Writes the defaults once, so the user has a file to edit.
    static func ensureConfig() {
        guard !FileManager.default.fileExists(atPath: configURL.path) else { return }
        save(HealthThresholds())
    }
}
