import Foundation

// What the person keeps for the terminal: servers of their own, commands they use often, and how much of a log a tab holds.
// Servers and commands are in one small file, terminal.json; nothing a program prints is ever written there.

/// A server typed in by hand. Of a key only the place of its file is kept here.
struct TermServer: Codable, Equatable {
    var id = UUID().uuidString
    var name = "", address = "", user = "", port = "", key = "", note = ""

    enum Problem: Equatable { case noName, name, taken, noAddress, address, user, port, key, note }

    /// Spaces around a word go, and `deploy@web.example` in the address is taken apart.
    var tidied: TermServer {
        var s = self
        func trim(_ t: String) -> String { t.trimmingCharacters(in: .whitespacesAndNewlines) }
        s.name = trim(name); s.address = trim(address); s.user = trim(user); s.port = trim(port); s.note = trim(note)
        if s.user.isEmpty, let at = s.address.lastIndex(of: "@") {
            s.user = String(s.address[..<at]); s.address = String(s.address[s.address.index(after: at)...])
        }
        return s
    }

    /// nil when ssh can be given it. The words end up on a command line, so each may hold only what belongs there.
    func problem(among others: [TermServer] = []) -> Problem? {
        func word(_ s: String, _ extra: String) -> Bool {
            s.utf8.count <= 255 && !s.hasPrefix("-") && s.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || extra.utf8.contains($0) }
        }
        if name.isEmpty { return .noName }
        if name.count > 60 || !TermCommand.isLine(name) { return .name }
        if others.contains(where: { $0.id != id && $0.name.compare(name, options: .caseInsensitive) == .orderedSame }) { return .taken }
        if address.isEmpty { return .noAddress }
        if !word(address, "._-:") { return .address }
        if !word(user, "._-@+") { return .user }
        if !port.isEmpty, !port.utf8.allSatisfy({ (48...57).contains($0) }) || !(1...65535).contains(Int(port) ?? 0) { return .port }
        if !key.isEmpty, !Self.isKeyPath(key) { return .key }
        return note.count > 300 || (!note.isEmpty && !TermCommand.isLine(note)) ? .note : nil
    }
    /// ssh fills in % and $ in the name of a key file by itself; such a path is not taken.
    static func isKeyPath(_ s: String) -> Bool {
        (s.hasPrefix("/") || s.hasPrefix("~/")) && s.utf8.count <= 1000 && TermCommand.isLine(s) && !s.contains { "%$\\\"".contains($0) }
    }

    /// `deploy@web.example:2222`, to read.
    var place: String { (user.isEmpty ? "" : user + "@") + (port.isEmpty ? address : (address.contains(":") ? "[\(address)]" : address) + ":" + port) }

    /// What follows `ssh`. nil when something in it will not do.
    var arguments: [String]? {
        guard problem() == nil else { return nil }
        var a: [String] = []
        if !port.isEmpty { a += ["-p", port] }
        if !key.isEmpty { a += ["-i", (key as NSString).expandingTildeInPath, "-o", "IdentitiesOnly=yes"] }
        return a + ["--", (user.isEmpty ? "" : user + "@") + address]
    }

    /// Key files in ~/.ssh, by name only: the ones with a `.pub` beside them.
    static func keys(home: String = NSHomeDirectory()) -> [String] {
        let all = Set((try? FileManager.default.contentsOfDirectory(atPath: home + "/.ssh")) ?? [])
        return all.filter { all.contains($0 + ".pub") && isKeyPath("~/.ssh/" + $0) }.sorted().prefix(50).map { "~/.ssh/" + $0 }
    }
}

/// A command used often. A click shows it whole; it is typed at the prompt by Paste, and run only by Run.
struct TermCommand: Equatable {
    var id = UUID().uuidString
    var name = "", text = "", group = ""

    enum Problem: Equatable { case empty, long, control, name, group }
    /// One space at the end stays: a word is still to be typed there.
    var tidied: TermCommand {
        var c = self
        c.text = text.trimmingCharacters(in: .whitespacesAndNewlines); if !c.text.isEmpty, text.hasSuffix(" ") { c.text += " " }
        c.group = group.trimmingCharacters(in: .whitespacesAndNewlines); c.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return c
    }
    /// As they are listed: group by group, first the ones without a name.
    static func inOrder(_ list: [TermCommand]) -> [TermCommand] {
        Set(list.map(\.group)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }.flatMap { g in
            let here = list.filter { $0.group == g }
            return here.filter(\.name.isEmpty) + here.filter { !$0.name.isEmpty }
        }
    }
    /// What Paste types: never a Return, nor any other key.
    var typed: String { Self.isLine(text) ? text : "" }
    /// Nothing is left to be typed in it, so it can be run as it stands: no word missing at the end, no `…` or `<name>` to fill in,
    /// and nothing the shell would go on asking about.
    var isWhole: Bool {
        guard problem == nil, !text.hasSuffix(" "), !text.contains("…") else { return false }
        if ["\\", "|", "&&"].contains(where: text.hasSuffix) { return false }
        return text.range(of: #"(^|[\s=/:@"'])<[\p{L}][\p{L}\p{N}_. -]*>($|[\s/:@"'])"#, options: .regularExpression) == nil
    }
    /// What Run types: Ctrl-U first, so that the line is this command alone, whatever was begun or pasted at the prompt before.
    var run: String? { isWhole ? "\u{15}" + text + "\r" : nil }
    /// Without a name the command is its own.
    var title: String { name.isEmpty ? text : name }
    var problem: Problem? {
        if text.isEmpty { return .empty }
        if text.utf8.count > 4000 { return .long }
        if !Self.isLine(text) { return .control }
        if name.count > 60 || !Self.isLine(name) { return .name }
        return group.count > 40 || !Self.isLine(group) ? .group : nil
    }
    /// One line of plain characters: nothing in it presses a key.
    static func isLine(_ s: String) -> Bool {
        !s.unicodeScalars.contains { $0.value < 32 || (127..<160).contains($0.value) || [.lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) }
    }
}

/// Until 1.36 a command could be saved to run at once when clicked (`runs`). That is not read any more. It is still written, as no,
/// so that an earlier version put back can open the file and does not run anything either.
extension TermCommand: Codable {
    private enum Key: String, CodingKey { case id, name, text, group, runs }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func text(_ k: Key) throws -> String { try c.decode(String.self, forKey: k) }
        self.init(id: try text(.id), name: try text(.name), text: try text(.text), group: try text(.group))
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name); try c.encode(text, forKey: .text); try c.encode(group, forKey: .group)
        try c.encode(false, forKey: .runs)
    }
}

/// Something that was removed, with what it takes to put it back into the file as that is by then, whatever was changed meanwhile.
struct TermGone {
    enum Thing { case server(TermServer, groups: [String]), command(TermCommand), group(TermGroup), folder(String, commands: [String]) }
    fileprivate var thing: Thing
    /// Those that stood before it, by id, and how many groups of commands had been renamed by then.
    fileprivate var before: [String] = [], renamed = 0
}

final class TermStore {
    private struct File: Codable {
        var version = 1, servers: [TermServer] = [], commands: [TermCommand] = [], groups: [TermGroup] = [], recent: [String] = []
        /// The groups of commands. Not in files of 1.36 and before: then they are those the commands name.
        var folders: [String]?
    }
    enum Failure: Error { case unreadable, full, disk }
    static let most = 500, version = 1

    let url: URL
    /// The keys the app itself looks after.
    var vault: TermKeyVault { TermKeyVault(beside: url) }
    private var file = File()
    /// The file is there but cannot be used (damaged, or of a newer version). It is left as it is, and nothing is saved.
    private(set) var isLocked = false
    var servers: [TermServer] { file.servers }
    var commands: [TermCommand] { file.commands }
    var groups: [TermGroup] { file.groups }
    /// The groups of commands, in the order they are listed; the empty ones too.
    var folders: [String] { TermFolder.inOrder(file.folders ?? []) }
    /// Where the person was last, newest first.
    var recent: [String] { file.recent }

    init(folder: URL) {
        url = folder.appendingPathComponent("terminal.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        guard let data = try? Data(contentsOf: url), data.count < 8 << 20, let f = try? JSONDecoder().decode(File.self, from: data), f.version <= Self.version else { isLocked = true; return }
        file = f
        // Checked again: the file may have been edited by hand.
        file.servers = f.servers.filter { $0.problem() == nil }
        file.commands = f.commands.filter { $0.problem == nil }
        file.groups = f.groups.filter(\.isFine)
        let named = (f.folders ?? []).filter(TermFolder.isFine)
        file.folders = TermFolder.inOrder(named + file.commands.map(\.group))
        if named.count != f.folders?.count ?? 0 { isLocked = true }
        if file.servers.count != f.servers.count || file.commands.count != f.commands.count || file.groups.count != f.groups.count { isLocked = true }   // never drop them from the file
    }

    /// Adds it, or puts it in the place of the one with the same id.
    func put(_ s: TermServer) throws { try change { Self.put(s, in: &$0.servers, \.id) } }
    func put(_ c: TermCommand) throws { try change { Self.put(c, in: &$0.commands, \.id) } }
    func put(_ g: TermGroup) throws { try change { Self.put(g.tidied, in: &$0.groups, \.id) } }
    /// What is removed can be put back with `restore`. nil: it was not there.
    @discardableResult
    func remove(group id: String) throws -> TermGone? {
        guard let i = file.groups.firstIndex(where: { $0.id == id }) else { return nil }
        let gone = TermGone(thing: .group(file.groups[i]), before: file.groups[..<i].map(\.id))
        try change { $0.groups.removeAll { $0.id == id } }
        return gone
    }
    func visited(_ place: String) { if file.recent.first != place { try? change { f in f.recent = Array(([place] + f.recent.filter { $0 != place }).prefix(8)) } } }
    /// The groups it is in keep its place and its name, to say who is missing.
    @discardableResult
    func remove(server id: String) throws -> TermGone? {
        guard let i = file.servers.firstIndex(where: { $0.id == id }) else { return nil }
        let s = file.servers[i], place = "saved:" + id, inside = file.groups.filter { $0.places.contains(place) }.map(\.id)
        let gone = TermGone(thing: .server(s, groups: inside), before: file.servers[..<i].map(\.id))
        try change { f in
            f.servers.removeAll { $0.id == id }
            for i in f.groups.indices where inside.contains(f.groups[i].id) { f.groups[i].names = (f.groups[i].names ?? [:]).merging([place: s.name]) { $1 } }
        }
        return gone
    }
    @discardableResult
    func remove(command id: String) throws -> TermGone? {
        guard let i = file.commands.firstIndex(where: { $0.id == id }) else { return nil }
        let gone = TermGone(thing: .command(file.commands[i]), before: file.commands[..<i].map(\.id), renamed: renamed.count)
        try change { $0.commands.removeAll { $0.id == id } }
        return gone
    }
    /// Back where it stood, in the group it was in. What was changed since stays as it is.
    func restore(_ g: TermGone) throws {
        try change { f in
            switch g.thing {
            case .server(let s, let groups):
                Self.back(s, g.before, in: &f.servers, \.id)
                for i in f.groups.indices where groups.contains(f.groups[i].id) { f.groups[i].names?["saved:" + s.id] = nil; f.groups[i] = f.groups[i].tidied }
            case .command(var c):
                for r in renamed.dropFirst(g.renamed) where r.old == c.group { c.group = r.new }
                c.group = TermFolder.settled(c.group, f.folders ?? [])
                Self.back(c, g.before, in: &f.commands, \.id)
            case .group(let one): Self.back(one, g.before, in: &f.groups, \.id)
            case .folder(let name, let commands):
                // One that was put in another group since stays there.
                let name = TermFolder.settled(name, f.folders ?? [])
                f.folders = (f.folders ?? []) + [name]
                for i in f.commands.indices where f.commands[i].group.isEmpty && commands.contains(f.commands[i].id) { f.commands[i].group = name }
            }
        }
    }
    /// After the nearest of those that stood before it and are still there.
    private static func back<T>(_ x: T, _ before: [String], in list: inout [T], _ id: KeyPath<T, String>) {
        guard !list.contains(where: { $0[keyPath: id] == x[keyPath: id] }) else { return }
        let ids = list.map { $0[keyPath: id] }, near = before.reversed().lazy.compactMap { ids.firstIndex(of: $0) }.first
        list.insert(x, at: near.map { $0 + 1 } ?? 0)
    }
    /// Names that groups of commands were given since the app was opened.
    private var renamed: [(old: String, new: String)] = []
    /// Its commands go with it.
    func rename(folder old: String, to new: String) throws {
        try change { f in
            f.folders = (f.folders ?? []).map { $0 == old ? new : $0 }
            for i in f.commands.indices where f.commands[i].group == old { f.commands[i].group = new }
        }
        renamed.append((old, new))
    }
    /// Its commands stay, in no group.
    @discardableResult
    func remove(folder name: String) throws -> TermGone? {
        guard folders.contains(name) else { return nil }
        let gone = TermGone(thing: .folder(name, commands: file.commands.filter { $0.group == name }.map(\.id)))
        try change { f in
            f.folders?.removeAll { $0 == name }
            for i in f.commands.indices where f.commands[i].group == name { f.commands[i].group = "" }
        }
        return gone
    }

    /// Told after every save, by whoever made it.
    nonisolated(unsafe) static var saved: () -> Void = {}
    /// What the other Mac has (Sync/SyncSettings.swift), in one save. What will not do is left out. A server keeps the key it has here:
    /// key files are this Mac's own.
    func follow(servers: [TermServer] = [], commands: [TermCommand] = [], groups: [TermGroup] = [], folders: [String] = [], without gone: Set<String> = [], withoutFolders: Set<String> = []) throws {
        try change { f in
            f.servers.removeAll { gone.contains("server." + $0.id) }
            f.commands.removeAll { gone.contains("command." + $0.id) }
            f.groups.removeAll { gone.contains("station." + $0.id) }
            for var s in servers { s.key = f.servers.first { $0.id == s.id }?.key ?? ""; if s.problem() == nil { Self.put(s, in: &f.servers, \.id) } }
            for c in commands where c.problem == nil { Self.put(c, in: &f.commands, \.id) }
            for g in groups where g.isFine { Self.put(g, in: &f.groups, \.id) }
            f.folders = ((f.folders ?? []) + folders.filter(TermFolder.isFine)).filter { !withoutFolders.contains($0) }
        }
    }

    private static func put<T>(_ x: T, in list: inout [T], _ id: KeyPath<T, String>) {
        if let i = list.firstIndex(where: { $0[keyPath: id] == x[keyPath: id] }) { list[i] = x } else { list.append(x) }
    }
    private func change(_ body: (inout File) -> Void) throws {
        guard !isLocked else { throw Failure.unreadable }
        var next = file
        body(&next)
        // A command saved with a new name for its group makes that group; the last command to go leaves it empty.
        next.folders = TermFolder.inOrder((next.folders ?? []) + next.commands.map(\.group))
        guard next.folders!.count <= Self.most, next.servers.count <= Self.most, next.commands.count <= Self.most, next.groups.count <= Self.most else { throw Failure.full }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try e.encode(next).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { throw Failure.disk }
        file = next
        Self.saved()
    }
}

/// The groups that are folded away, by key: `commands/` and a group's name, `station/` and a section's. New ones are open.
struct TermFolds: Equatable {
    private(set) var shut: [String] = []   // the latest last
    static let most = 500
    private static let name = "terminalFolded"

    static func saved(_ d: UserDefaults = .standard) -> TermFolds { TermFolds(shut: Array((d.stringArray(forKey: name) ?? []).suffix(most))) }
    func save(_ d: UserDefaults = .standard) { d.set(shut, forKey: Self.name) }
    /// While something is searched for every group is open, so nothing found stays out of sight.
    func isOpen(_ key: String, searching: Bool = false) -> Bool { searching || !shut.contains(key) }
    /// A group that got another name is as it was.
    mutating func rename(_ old: String, to new: String) { shut = shut.filter { $0 != new }.map { $0 == old ? new : $0 } }
    mutating func forget(_ key: String) { shut.removeAll { $0 == key } }
    mutating func turn(_ key: String) {
        if let i = shut.firstIndex(of: key) { shut.remove(at: i) } else { shut = (shut + [key]).suffix(Self.most) }
    }
}

/// How much a tab keeps, whichever comes first. In memory only.
struct TermKeep: Equatable {
    var lines = 10_000, megabytes = 32
    static let lineSteps = [10_000, 50_000, 100_000, 200_000], megabyteSteps = [32, 64, 128, 256]
    private static let linesKey = "terminalLines", megabytesKey = "terminalMegabytes"

    static func saved(_ d: UserDefaults = .standard) -> TermKeep {
        var k = TermKeep()
        if case let n = d.integer(forKey: linesKey), lineSteps.contains(n) { k.lines = n }
        if case let n = d.integer(forKey: megabytesKey), megabyteSteps.contains(n) { k.megabytes = n }
        return k
    }
    /// With so much kept already, some of it goes at once.
    func cuts(lines n: Int, bytes: Int) -> Bool { n > lines || bytes > megabytes << 20 }
    func save(_ d: UserDefaults = .standard) { d.set(lines, forKey: Self.linesKey); d.set(megabytes, forKey: Self.megabytesKey) }
}
