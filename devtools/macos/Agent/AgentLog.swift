import Foundation

// What agents changed: who (the name the client gave itself), what, when, and what it takes to put it back. A small file
// beside the data, readable by this user only; the newest hundred are kept.

struct AgentEntry: Codable, Identifiable, Equatable {
    var id: String
    var at: Double
    var client: String
    var area: AgentLog.Area
    /// What was done and to what, apart so it can be said in either language: "add", "read one page".
    var verb: String
    var subject: String
    /// JSON the area's undo reads.
    var undo: String
    var undone: Double? = nil

    var words: String {
        let what = "“\(subject)”"
        return switch verb {
        case "add": L("Added \(what)", "Đã thêm \(what)")
        case "edit": L("Edited \(what)", "Đã sửa \(what)")
        case "done": L("Marked \(what) done", "Đánh dấu \(what) đã làm")
        case "not_done": L("Unmarked \(what)", "Bỏ đánh dấu \(what)")
        case "skip": L("Skipped \(what)", "Ghi nghỉ \(what)")
        case "archive": L("Archived \(what)", "Đã cất \(what)")
        case "pause": L("Paused \(what)", "Tạm dừng \(what)")
        case "restore": L("Restored \(what)", "Khôi phục \(what)")
        case "remove": L("Removed \(what)", "Đã bỏ \(what)")
        default: what
        }
    }
}

@MainActor
final class AgentLog {
    enum Area: String, Codable { case habits, follows, characters }
    static let most = 100

    private let url: URL
    private let clock: () -> Date
    private(set) var entries: [AgentEntry]
    static let changed = Notification.Name("AgentLog.changed")

    init(directory: URL, clock: @escaping () -> Date = Date.init) {
        url = directory.appendingPathComponent("agent-log.json")
        self.clock = clock
        entries = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([AgentEntry].self, from: $0) } ?? []
    }

    func add(client: String, area: Area, verb: String, subject: String, undo: Any) {
        let json = (try? JSONSerialization.data(withJSONObject: undo, options: [.sortedKeys, .fragmentsAllowed])).map { String(decoding: $0, as: UTF8.self) } ?? "null"
        entries.append(AgentEntry(id: UUID().uuidString.lowercased(), at: clock().timeIntervalSince1970, client: client, area: area,
                                  verb: verb, subject: String(subject.prefix(80)), undo: json))
        if entries.count > Self.most { entries.removeFirst(entries.count - Self.most) }
        save()
    }

    /// The changes of the last week that can still be taken back, newest first.
    func recent(_ area: Area, days: Double = 7) -> [AgentEntry] {
        let from = clock().timeIntervalSince1970 - days * 86_400
        return entries.filter { $0.area == area && $0.undone == nil && $0.at >= from }.reversed()
    }

    func entry(_ id: String) -> AgentEntry? { entries.first { $0.id == id } }

    func markUndone(_ id: String) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].undone = clock().timeIntervalSince1970
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: url, options: [.atomic])
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}
