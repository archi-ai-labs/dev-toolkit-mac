import Foundation

/// A command that was run, once for each place however often.
struct TermRan: Codable, Equatable {
    var text: String
    /// Where: the place's id, and the name it had.
    var place: String, name: String
    var at: Date, times = 1
}

/// The commands that were run, newest first. In a file of its own on this Mac, for the person alone to read; it is left out of
/// Time Machine, and no other part of the app opens it.
final class TermRecall {
    static let most = 1000, days = 90.0
    private static let off = "terminalHistoryOff"
    static func isOn(_ d: UserDefaults = .standard) -> Bool { !d.bool(forKey: off) }
    static func turn(on: Bool, _ d: UserDefaults = .standard) { d.set(!on, forKey: off) }

    private struct File: Codable { var version = 1, rules: Int?, ran: [TermRan] = [] }
    let url: URL
    /// Of a newer version: it is left as it is, and nothing is saved.
    private(set) var isLocked = false
    private(set) var all: [TermRan] = []
    private var waiting: DispatchWorkItem?

    init(folder: URL, now: Date = Date()) {
        url = folder.appendingPathComponent("terminal-history.json")
        guard let data = try? Data(contentsOf: url), data.count < 16 << 20 else { return }
        if let v = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["version"] as? Int, v > 1 { isLocked = true; return }
        guard let f = try? Self.decoder.decode(File.self, from: data) else { return }   // damaged: there is nothing in it to save
        all = f.ran.filter { !$0.text.isEmpty && TermCommand.isLine($0.text) }
        if f.rules != TermSecret.version {   // the rules for secrets have become stricter since; slow, so only then
            let rules = TermSecret.rules()
            all.removeAll { TermSecret.isIn($0.text, rules) }
        }
        if trim(now) || all.count != f.ran.count || f.rules != TermSecret.version { save() }
    }

    func add(_ text: String, place: String, name: String, at now: Date = Date()) {
        guard !isLocked else { return }
        var r = TermRan(text: text, place: place, name: name, at: now)
        if let i = all.firstIndex(where: { $0.text == text && $0.place == place }) { r.times = all[i].times + 1; all.remove(at: i) }
        all.insert(r, at: 0)
        trim(now)
        saveSoon()
    }
    func remove(_ r: TermRan) { all.removeAll { $0.text == r.text && $0.place == r.place }; save() }
    func clear() { all = []; save() }
    /// Those that were removed, in their places by date. One that was run again since is one line, with every time counted.
    func restore(_ old: [TermRan], now: Date = Date()) {
        guard !isLocked else { return }
        struct Key: Hashable { var text: String, place: String }
        var at: [Key: Int] = [:], list = all
        for (i, r) in list.enumerated() { at[Key(text: r.text, place: r.place)] = i }
        for r in old {
            if let i = at[Key(text: r.text, place: r.place)] { list[i].times += r.times; if r.at > list[i].at { list[i].at = r.at } }
            else { at[Key(text: r.text, place: r.place)] = list.count; list.append(r) }
        }
        all = list.enumerated().sorted { ($1.element.at, $0.offset) < ($0.element.at, $1.offset) }.map(\.element)
        trim(now); save()
    }
    @discardableResult
    private func trim(_ now: Date) -> Bool {
        let n = all.count, oldest = now.addingTimeInterval(-Self.days * 86_400)
        while let l = all.last, all.count > Self.most || l.at < oldest { all.removeLast() }
        return all.count != n
    }

    /// `place`: only what was run there; nil: everywhere. By day, the newest first.
    static func days(_ all: [TermRan], place: String?, words: String, _ calendar: Calendar = .current) -> [(day: Date, ran: [TermRan])] {
        var out: [(day: Date, ran: [TermRan])] = []
        for r in all where (place == nil || r.place == place) && (TermRecipe.found(words, in: r.text) || (place == nil && TermRecipe.found(words, in: r.name))) {
            let d = calendar.startOfDay(for: r.at)
            if out.last?.day == d { out[out.count - 1].ran.append(r) } else { out.append((d, [r])) }
        }
        return out
    }

    // MARK: The file

    /// A burst of commands is written once.
    private func saveSoon() {
        guard waiting == nil else { return }
        let w = DispatchWorkItem { [weak self] in self?.save() }
        waiting = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: w)
    }
    func saveNow() { if waiting != nil { save() } }
    private func save() {
        waiting?.cancel(); waiting = nil
        guard !isLocked else { return }
        if all.isEmpty { try? FileManager.default.removeItem(at: url); return }
        guard let data = try? Self.encoder.encode(File(rules: TermSecret.version, ran: all)) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Closed to others from the first byte, and only then in the place of the old one.
        let new = url.appendingPathExtension("new")
        try? FileManager.default.removeItem(at: new)
        guard FileManager.default.createFile(atPath: new.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        if rename(new.path, url.path) != 0 { try? FileManager.default.removeItem(at: new); return }
        var u = url, v = URLResourceValues(); v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
    }
    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; e.outputFormatting = [.withoutEscapingSlashes]; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970; return d }()
}
