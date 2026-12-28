import Foundation

/// The pointers that are changed, by the names macOS 26 and later draw them from.
/// `busy` is the arrow while something is still opening. The spinning ball of an app that does not answer is left alone on
/// purpose: it has 30 frames, macOS takes no more than 24 back, so once changed it could not be given back as it was.
enum PointerRole: String, CaseIterable, Codable {
    case arrow, hand, busy
    var name: String {
        switch self {
        case .arrow: "com.apple.coregraphics.ArrowS"
        case .hand: "com.apple.cursor.13"
        case .busy: "com.apple.cursor.4"
        }
    }
}

/// Changes the pointers and gives the originals back. The pointer belongs to the whole Mac, so:
/// - the originals are on disk before the first change, and our own art can never take their place there;
/// - an original is written back once before the first change; one that does not come out the same is never changed;
/// - every change is read back, and undone when the system did not take it;
/// - a pointer that somebody else changed meanwhile is left alone.
/// Only the holder of `claim` may change anything. The kernel frees the claim when its holder dies, however it dies.
final class PointerKeeper {
    enum Trouble: Error, Equatable {
        case noOriginal(String), noWayBack(String), notKept(String), refused(String), elsewhere, notGivenBack(String)
    }
    struct Entry: Codable { var role: PointerRole; var original: PointerImage?; var ours: PointerImage }
    enum State { case off, on, changedElsewhere }

    private let server: PointerServer, folder: URL
    private var journal: URL { folder.appendingPathComponent("changed.plist") }
    private func first(_ role: PointerRole) -> URL { folder.appendingPathComponent("original-\(role.rawValue).plist") }
    private var lock: Int32 = -1

    init(server: PointerServer, folder: URL) throws {
        self.server = server; self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    deinit { if lock >= 0 { close(lock) } }

    // MARK: One at a time

    /// Takes the right to change pointers. False: another copy has it. `wait`: sleeps until that one is gone.
    func claim(wait: Bool = false) -> Bool {
        if lock >= 0 { return true }
        let file = open(folder.appendingPathComponent("lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)   // never handed to a child
        guard file >= 0 else { return false }
        while flock(file, wait ? LOCK_EX : LOCK_EX | LOCK_NB) != 0 {
            if errno == EINTR { continue }
            close(file); return false
        }
        lock = file
        return true
    }

    // MARK: Files

    private func load<T: Decodable>(_ type: T.Type, _ url: URL) -> T? { (try? Data(contentsOf: url)).flatMap { try? PropertyListDecoder().decode(type, from: $0) } }
    private func save<T: Encodable>(_ value: T, _ url: URL) throws {
        let coder = PropertyListEncoder(); coder.outputFormat = .binary
        try coder.encode(value).write(to: url, options: .atomic)
    }
    var entries: [Entry] { load([Entry].self, journal) ?? [] }

    /// Our canvases have sizes that no pointer of macOS has, so our art is known even when every file is lost.
    private func isOurs(_ image: PointerImage, _ role: PointerRole) -> Bool { image.size == PointerArt.canvas(role) || PointerArt.formerCanvases.contains(image.size) }

    // MARK: Change

    func apply(_ art: [PointerRole: PointerImage]) throws {
        guard lock >= 0 else { throw Trouble.elsewhere }
        var plan = entries
        for role in PointerRole.allCases where art[role] != nil {
            let now = server.read(role.name)
            if let i = plan.firstIndex(where: { $0.role == role }) {
                // Changed already: the kept original stays, unless somebody else put a new pointer there.
                if let now, !isOurs(now, role) { plan[i].original = now }
                plan[i].ours = art[role]!
            } else {
                if let now, !isOurs(now, role) {
                    guard server.write(role.name, now) == 0, server.read(role.name)?.matches(now) == true else { throw Trouble.noWayBack(role.name) }
                }
                var original = now
                if let now, isOurs(now, role) { original = load(PointerImage.self, first(role)) }   // the list was lost, the original was not
                // The arrow is always there. The hand may not be loaded yet: then giving it back means taking ours away.
                if original == nil, role == .arrow || now != nil { throw Trouble.noOriginal(role.name) }
                plan.append(Entry(role: role, original: original, ours: art[role]!))
            }
            if let original = plan.first(where: { $0.role == role })?.original, load(PointerImage.self, first(role)) == nil { try save(original, first(role)) }
        }
        try save(plan, journal)
        guard entries.count == plan.count, zip(entries, plan).allSatisfy({ a, b in
            b.original.map { a.original?.matches($0) == true } ?? (a.original == nil) }) else { throw Trouble.notKept(journal.path) }

        for entry in plan where art[entry.role] != nil {
            let answer = server.write(entry.role.name, entry.ours)
            guard answer == 0, server.read(entry.role.name)?.matches(entry.ours) == true else {
                _ = try? restore()
                throw Trouble.refused("\(entry.role.name) (\(answer))")
            }
        }
        server.refresh()
    }

    // MARK: Give back

    /// Gives back what was changed and proves it by reading. Safe to call at any time. Returns the pointers that were given back.
    @discardableResult func restore() throws -> [PointerRole] {
        guard lock >= 0 else { throw Trouble.elsewhere }
        var back: [PointerRole] = [], left: [Entry] = [], known = entries
        for role in PointerRole.allCases where !known.contains(where: { $0.role == role }) {
            if let now = server.read(role.name), isOurs(now, role) { known.append(Entry(role: role, original: load(PointerImage.self, first(role)), ours: now)) }
        }
        for entry in known {
            guard let now = server.read(entry.role.name), isOurs(now, entry.role) else { continue }   // not ours any more: leave it
            let name = entry.role.name
            if let original = entry.original {
                _ = server.write(name, original)
                if server.read(name)?.matches(original) != true { left.append(entry); continue }
            } else {
                _ = server.remove(name)
                if let after = server.read(name), isOurs(after, entry.role) { left.append(entry); continue }
            }
            back.append(entry.role)
        }
        if !back.isEmpty { server.refresh() }
        if left.isEmpty { try? FileManager.default.removeItem(at: journal) } else {
            try? save(left, journal)
            throw Trouble.notGivenBack(left.map(\.role.name).joined(separator: ", "))
        }
        return back
    }

    // MARK: Look again

    /// What the system shows now. After sleep or a display change macOS may have loaded its own pointers again.
    func state() -> State {
        let mine = entries
        if mine.isEmpty { return .off }
        for entry in mine {
            guard let now = server.read(entry.role.name) else { return .off }
            if isOurs(now, entry.role) { continue }
            if let original = entry.original, now.matches(original) { return .off }
            return .changedElsewhere
        }
        return .on
    }
}
