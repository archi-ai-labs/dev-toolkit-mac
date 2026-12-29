import Foundation

// How much room Dev Buddy's own data takes on this Mac, and how fast it grows: measured when the buddy starts and every
// six hours, one number kept per day for 30 days. A big jump in a week is said once, so a runaway file is caught early.

struct BuddyStorage: Sendable {
    struct Part: Sendable, Equatable { var name: String, bytes: Int64 }

    /// Biggest first.
    var parts: [Part] = []
    var total: Int64 { parts.reduce(0) { $0 + $1.bytes } }

    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let folder = SupportFolder.url
    /// Kept by macOS for the app: web storage and caches.
    static let others = ["Library/Caches/local.devtools.menubar", "Library/WebKit/local.devtools.menubar", "Library/HTTPStorages/local.devtools.menubar"]

    /// Each thing in the data folder, and the app's caches. Off the main thread: it walks folders.
    static func measure() -> BuddyStorage {
        let fm = FileManager.default
        var parts: [Part] = []
        for u in (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            let b = size(u)
            if b > 0 { parts.append(Part(name: u.lastPathComponent, bytes: b)) }
        }
        for o in others {
            let b = size(home.appendingPathComponent(o))
            if b > 0 { parts.append(Part(name: L("Cache", "Bộ nhớ đệm") + " · " + (o.split(separator: "/").dropLast().last.map(String.init) ?? o), bytes: b)) }
        }
        return BuddyStorage(parts: parts.sorted { $0.bytes > $1.bytes })
    }

    /// Bytes on disk of a file, or of everything under a folder.
    static func size(_ u: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return 0 }
        guard v.isDirectory == true else { return Int64(v.totalFileAllocatedSize ?? 0) }
        var sum: Int64 = 0
        let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
        while let f = e?.nextObject() as? URL { sum += Int64((try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0) }
        return sum
    }

    // MARK: Over time

    /// One total per day ("2026-12-22" → bytes), the last 30 days.
    struct History: Sendable, Equatable {
        static let keep = 30, key = "buddy.storage.days"
        var days: [String: Int64] = [:]

        /// Kept: it is asked at every reading, and making it costs far more than using it.
        private static let days: DateFormatter = {
            let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .autoupdatingCurrent; f.dateFormat = "yyyy-MM-dd"
            return f
        }()
        static func day(_ d: Date) -> String { days.string(from: d) }

        mutating func note(_ bytes: Int64, on d: Date = Date()) {
            days[Self.day(d)] = bytes
            if days.count > Self.keep { for k in days.keys.sorted().prefix(days.count - Self.keep) { days[k] = nil } }
        }

        /// Growth since about a week ago: against the newest day at least 7 days old, else the oldest kept. nil with
        /// nothing older than today.
        func week(now: Date = Date()) -> Int64? {
            let today = Self.day(now), weekAgo = Self.day(now.addingTimeInterval(-7 * 86_400))
            guard let latest = days[today] else { return nil }
            let older = days.keys.filter { $0 < today }.sorted()
            guard let base = older.last(where: { $0 <= weekAgo }) ?? older.first, let then = days[base] else { return nil }
            return latest - then
        }

        static func load() -> History { History(days: (UserDefaults.standard.dictionary(forKey: key) as? [String: NSNumber] ?? [:]).mapValues(\.int64Value)) }
        func save() { UserDefaults.standard.set(days.mapValues { NSNumber(value: $0) }, forKey: Self.key) }
    }

    /// Worth saying: more than 1 GB in all, or 200 MB more than a week ago.
    static func worrying(total: Int64, week: Int64?) -> Bool { total > 1 << 30 || (week ?? 0) > 200 << 20 }

    static func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    static func change(_ n: Int64) -> String { (n >= 0 ? "+" : "−") + bytes(abs(n)) }
}
