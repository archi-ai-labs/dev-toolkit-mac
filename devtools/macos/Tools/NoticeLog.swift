import Foundation

/// The notifications that were sent, for Settings › Notification log. One JSON line each in `notices.jsonl` in the support
/// folder, readable only by the user: it holds titles, which never leave this Mac. Kept for 30 days, and never more than `most`.
/// The menu bar app and a reading run by launchd may both write, so each change holds a lock on the file.
struct NoticeLog {
    struct Entry: Equatable, Codable {
        /// Seconds since 1970, the id and category the notification had at macOS, and the session it opens.
        var at: Double, id: String, category = "", session: String?
        var title: String, detail: String
        enum CodingKeys: String, CodingKey { case at = "t", id = "i", category = "c", session = "s", title = "n", detail = "d" }
    }
    /// The same thing told several times on one day is one row, with the words of the last time.
    struct Row: Equatable { var entry: Entry, count: Int }

    static let days = 30.0, most = 2_000
    let file: URL

    func add(_ new: [Entry]) {
        guard !new.isEmpty else { return }
        change { text in
            let kept = Self.keep(Self.read(text) + new, now: new.map(\.at).max()!)
            // Rewritten only when something is too old or too many; else the new lines go at the end.
            return kept.count == text.split(separator: "\n").count + new.count ? text + Self.lines(new) : Self.lines(kept)
        }
    }
    func entries(now: Double = Date().timeIntervalSince1970) -> [Entry] {
        Self.keep((try? String(contentsOf: file, encoding: .utf8)).map(Self.read) ?? [], now: now)
    }
    func clear() { change { _ in "" } }

    static func keep(_ all: [Entry], now: Double) -> [Entry] { Array(all.filter { now - $0.at < days * 86_400 }.suffix(most)) }

    /// Newest first.
    static func rows(_ all: [Entry], calendar: Calendar = .current) -> [Row] {
        var out: [Row] = [], place: [String: Int] = [:]
        for e in all.sorted(by: { $0.at > $1.at }) {
            let key = "\(calendar.startOfDay(for: Date(timeIntervalSince1970: e.at)).timeIntervalSince1970) \(e.id)"
            if let i = place[key] { out[i].count += 1 } else { place[key] = out.count; out.append(Row(entry: e, count: 1)) }
        }
        return out
    }

    // MARK: The file

    private static func read(_ text: String) -> [Entry] {
        text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Entry.self, from: Data($0.utf8)) }
    }
    private static func lines(_ all: [Entry]) -> String {
        all.compactMap { (try? JSONEncoder().encode($0)).flatMap { String(data: $0, encoding: .utf8) } }.map { $0 + "\n" }.joined()
    }
    private func change(_ edit: (String) -> String) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(file.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        fchmod(fd, 0o600)
        guard flock(fd, LOCK_EX) == 0 else { return }
        defer { flock(fd, LOCK_UN); try? h.close() }
        let old = (try? h.readToEnd()).flatMap { String(data: $0, encoding: .utf8) } ?? "", new = edit(old)
        guard new != old else { return }
        if !old.isEmpty, new.hasPrefix(old) { try? h.seekToEnd(); try? h.write(contentsOf: Data(new.utf8.dropFirst(old.utf8.count))) }
        else { try? h.truncate(atOffset: 0); try? h.write(contentsOf: Data(new.utf8)) }
    }
}

extension NoticeLog {
    static let shared = NoticeLog(file: SupportFolder.url.appendingPathComponent("notices.jsonl"))
}
