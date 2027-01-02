import Foundation

// Two Macs in step: the rules, with no network, no settings and no clock of their own. Every setting, saved command or
// character is one item under a key ("keys.clip", "command.<id>"). The later edit of an item wins. Both Macs send all
// their items each time, so a Mac that was off, or a connection that broke, costs nothing but time.

/// When an item was last edited, and on which Mac. Times only go up (`SyncBook.tick`), so an edit made after seeing
/// another one always beats it, also when the two clocks differ.
struct SyncStamp: Codable, Equatable, Comparable {
    var at: Double, by: String
    static func < (a: SyncStamp, b: SyncStamp) -> Bool { (a.at, a.by) < (b.at, b.by) }
}

/// `v` is JSON; nil: removed.
struct SyncItem: Codable, Equatable {
    var v: Data?
    var s: SyncStamp
}

enum SyncGroup: String, Codable, CaseIterable {
    case look, keys, buddy, commands, servers
    /// Servers name machines the person may not want told elsewhere: off until switched on, on both Macs.
    static let usual: Set<SyncGroup> = [.look, .keys, .buddy, .commands]

    static func kind(_ key: String) -> String { String(key.prefix { $0 != "." }) }
    private static let of: [String: SyncGroup] = ["look": .look, "keys": .keys, "buddy": .buddy, "cast": .buddy, "command": .commands, "folder": .commands, "server": .servers, "station": .servers]
    /// nil: from a newer version. Kept and passed on, never applied.
    static func of(_ key: String) -> SyncGroup? { of[kind(key)] }
    /// Kept in lists: at first both Macs' own stay. The rest exists once, and one Mac's choice is taken.
    static func isList(_ key: String) -> Bool { ["cast", "command", "folder", "server", "station"].contains(kind(key)) }
}

/// What this Mac has now. A group that could not be read is missing, which never counts as "all removed".
struct SyncNow: Equatable {
    var groups: [SyncGroup: [String: Data]] = [:]
    /// Items that stay on this Mac because something in them looks like a secret: not sent, not overwritten, not missed.
    var held: Set<String> = []
    /// Kinds of list ("command", "cast") whose file is not there at all: new, or lost. Lost is not "all removed".
    var blank: Set<String> = []
    subscript(_ key: String) -> Data? { SyncGroup.of(key).flatMap { groups[$0]?[key] } }
}

/// What the two Macs say to each other.
struct SyncPack: Codable, Equatable {
    var version = 1, app = "", groups: [String] = [], items: [String: SyncItem] = [:]

    static let most = 4 << 20, mostItems = 4000, longestKey = 160, longest = 128 << 10
    func data() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    /// nil: not something this version takes.
    static func read(_ d: Data) -> SyncPack? {
        guard d.count <= most, let p = try? JSONDecoder().decode(SyncPack.self, from: d), p.version == 1, p.items.count <= mostItems,
              p.items.allSatisfy({ !$0.key.isEmpty && $0.key.utf8.count <= longestKey && ($0.value.v?.count ?? 0) <= longest && $0.value.s.at.isFinite && $0.value.s.at >= 0 && $0.value.s.by.utf8.count <= 64 })
        else { return nil }
        return p
    }
}

/// An edit of the last days, to read and to take back.
struct SyncLine: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var key: String, at: Double
    /// Made on the other Mac.
    var theirs: Bool
    /// What was here before (nil: nothing was), and what the edit put there.
    var before: Data?, after: Data?
    /// Both Macs had edited it. `before` is then this Mac's edit, which was the earlier one.
    var clash = false
}

/// Everything remembered about the pair, in one small file.
struct SyncBook: Codable, Equatable {
    struct Mac: Codable, Equatable { var id: String, name: String, host: String, route: String, mine: Bool }

    var version = 1
    /// This Mac's id when the pair was made.
    var me: String, mac: Mac
    var groups: Set<SyncGroup> = SyncGroup.usual
    var theirGroups: [String]?
    var items: [String: SyncItem] = [:]
    /// What this Mac had at the last look. Kept apart from `items`: a version that stores less of an item than it was sent
    /// has not edited it.
    var seen: [String: Data] = [:]
    /// The stamp both Macs had at the last exchange.
    var agreed: [String: SyncStamp] = [:]
    var clock = 0.0
    var lines: [SyncLine] = []
    /// What this Mac had before the pair was made.
    var before: [String: Data] = [:]
    /// Until an exchange brings nothing new (the first two or three): nothing is listed as an edit, and doubles are put together.
    var joining = true, leads: Bool
    private var calm = false
    var stopped = false
    var last: Double?

    static let mostLines = 20, tombs = 90 * 86_400.0

    /// `leads`: the settings of this Mac are the ones to start from.
    init(me: String, mac: Mac, leads: Bool, now: SyncNow, at: Double) {
        self.me = me; self.mac = mac; self.leads = leads
        for (key, v) in now.groups.values.flatMap({ $0 }) {
            seen[key] = v; before[key] = v
            // The Mac that follows steps back for everything there is once; what is in lists it brings along.
            items[key] = SyncItem(v: v, s: SyncStamp(at: leads ? at : SyncGroup.isList(key) ? 1 : 0, by: me))
        }
        clock = leads ? at : 1
    }

    private mutating func tick(_ now: Double) -> SyncStamp { clock = max(now, clock + 0.001); return SyncStamp(at: clock, by: me) }

    // MARK: Edits made here

    /// Compares this Mac with the last look. Returns whether something is new.
    @discardableResult
    mutating func look(_ now: SyncNow, at: Double) -> Bool {
        var new = false
        for (group, all) in now.groups {
            for key in all.keys.sorted() where seen[key] != all[key] {
                edit(key, all[key], at: at); new = true
            }
            for key in seen.keys.sorted() where SyncGroup.of(key) == group && all[key] == nil && SyncGroup.isList(key) && !now.held.contains(key) && !now.blank.contains(SyncGroup.kind(key)) {
                edit(key, nil, at: at); new = true
            }
        }
        return new
    }
    /// What has to be written again because its file was lost.
    func lost(_ now: SyncNow) -> [String: Data?] {
        var out: [String: Data?] = [:]
        for k in seen.keys where now.blank.contains(SyncGroup.kind(k)) { if let v = items[k]?.v { out.updateValue(v, forKey: k) } }
        return out
    }
    private mutating func edit(_ key: String, _ v: Data?, at: Double) {
        let old = seen[key]
        seen[key] = v
        items[key] = SyncItem(v: v, s: tick(at))
        if !joining { note(SyncLine(key: key, at: at, theirs: false, before: old, after: v)) }
    }
    private mutating func note(_ l: SyncLine) {
        // Typing in a field, dragging a slider: one line, which goes back to where it began.
        if let i = lines.firstIndex(where: { $0.key == l.key }), i == 0, lines[0].theirs == l.theirs, !l.clash, !lines[0].clash, l.at - lines[0].at < 60 {
            lines[0].at = l.at; lines[0].after = l.after
            if lines[0].before == lines[0].after { lines.removeFirst() }
            return
        }
        lines = Array(([l] + lines).prefix(Self.mostLines))
    }

    // MARK: The exchange

    /// Sent at all: on here, and on over there as far as that Mac has said. Before its first word that is what is usual, so never
    /// servers. What has to wait for that goes in the next round (`waiting`).
    func tells(_ g: SyncGroup) -> Bool { groups.contains(g) && (theirGroups.map { $0.contains(g.rawValue) } ?? SyncGroup.usual.contains(g)) }

    /// What is sent: the groups that are on on both Macs. Removed items go along, or the other Mac would bring them back.
    func pack(app: String, now: SyncNow) -> SyncPack {
        SyncPack(app: app, groups: groups.map(\.rawValue).sorted(),
                 items: items.filter { k, _ in (SyncGroup.of(k).map(tells) ?? true) && !now.held.contains(k) })
    }

    /// Takes in what the other Mac has. Returns what has to change here: key → value, nil to remove.
    /// `now` was looked at just before (`look`), so nothing edited here is unknown.
    mutating func take(_ p: SyncPack, now: SyncNow, at: Double) -> [String: Data?] {
        theirGroups = p.groups
        var out: [String: Data?] = [:]
        for key in p.items.keys.sorted() {
            guard let theirs = p.items[key] else { continue }
            clock = max(clock, theirs.s.at)
            let group = SyncGroup.of(key), mine = items[key]
            // Off here, or unreadable just now, or held: as if it had not been sent, so it is taken later.
            if let group, !groups.contains(group) || now.groups[group] == nil || now.held.contains(key) { continue }
            if let mine, theirs.s <= mine.s { continue }
            items[key] = theirs
            guard group != nil, mine?.v != theirs.v else { continue }
            out.updateValue(theirs.v, forKey: key)
            guard !joining else { continue }
            let clash = mine.map { $0.s != agreed[key] && $0.s.by == me } ?? false
            note(SyncLine(key: key, at: at, theirs: true, before: mine?.v, after: theirs.v, clash: clash))
        }
        if joining, !leads {
            // The same command saved on both Macs, each with an id of its own: one is enough.
            func text(_ v: Data?) -> String? {
                guard let v, var o = try? JSONSerialization.jsonObject(with: v) as? [String: Any], o.removeValue(forKey: "id") != nil else { return nil }
                return (try? JSONSerialization.data(withJSONObject: o, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) }
            }
            let live = items.filter { k, i in SyncGroup.isList(k) && i.v != nil }
            let have = Set(live.compactMap { k, i in i.s.by == mac.id ? text(i.v).map { SyncGroup.kind(k) + $0 } : nil })
            for (k, i) in live where i.s.by == me && !now.held.contains(k) && SyncGroup.of(k).map({ groups.contains($0) && now.groups[$0] != nil }) == true {
                guard let t = text(i.v), have.contains(SyncGroup.kind(k) + t) else { continue }
                items[k] = SyncItem(v: nil, s: tick(at)); out.updateValue(nil, forKey: k)
            }
        }
        calm = out.isEmpty
        return out
    }

    /// The changes of `take` are in place; `now` is this Mac read again. What it made of them is not an edit.
    mutating func applied(_ keys: some Sequence<String>, now: SyncNow) { for k in keys where !now.held.contains(k) { seen[k] = now[k] } }

    /// Both Macs have `p` now.
    mutating func settled(_ p: SyncPack, at: Double) {
        for (k, i) in p.items where items[k]?.s == i.s { agreed[k] = i.s }
        last = at
        if calm { joining = false }
        for (k, i) in items where i.v == nil && at - i.s.at > Self.tombs && agreed[k] == i.s { items[k] = nil; agreed[k] = nil }
    }

    /// Edits of this Mac the other one does not have yet.
    func waiting(_ now: SyncNow) -> Int {
        items.filter { k, i in i.s != agreed[k] && i.s.by == me && !now.held.contains(k) && (SyncGroup.of(k).map(tells) ?? false) }.count
    }

    // MARK: Back

    /// Takes one line back: what this Mac has to change. Done as an edit, so the other Mac follows. nil: no such line.
    func undo(_ id: String) -> [String: Data?]? { lines.first { $0.id == id }.map { [$0.key: $0.before] } }
    mutating func forget(line id: String) { lines.removeAll { $0.id == id } }

    /// As it was before the pair: what changed goes back, what came from the other Mac goes. What was added here since stays.
    func undoAll(_ now: SyncNow) -> [String: Data?] {
        var out: [String: Data?] = [:]
        for (k, v) in before where SyncGroup.of(k).map({ now.groups[$0] != nil }) == true && !now.held.contains(k) && now[k] != v { out.updateValue(v, forKey: k) }
        for all in now.groups.values { for k in all.keys where before[k] == nil && items[k]?.s.by == mac.id { out.updateValue(nil, forKey: k) } }
        return out
    }
}
