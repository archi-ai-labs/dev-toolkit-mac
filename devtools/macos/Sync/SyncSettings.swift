import AppKit

// What two Macs share (Sync/SyncCore.swift): read from where each setting lives, and put back through the same doors the page
// uses, so that it shows at once. Never here: passwords, keys, the Vault, the clipboard's history, anything measured.

@MainActor final class SyncSettings: SyncSource {
    /// The app's own doors, set at launch.
    struct Doors {
        var language: (Lang) -> Void = { _ in }, theme: (String) -> Void = { _ in }, bar: (MenuBarLook) -> Void = { _ in }
        /// All that changed at once, so that two can trade places. What another app holds here stays off on this Mac.
        var keys: ([String: (HotkeyBinding, Bool)]) -> Void = { _ in }, flick: (Bool) -> Void = { _ in }
        var buddy: BuddyController?
        var cast: () -> Void = {}
    }
    var doors = Doors()

    private static func json(_ v: Any) -> Data? { try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes]) }
    private static func json<T: Encodable>(of v: T) -> Data? {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? e.encode(v)
    }
    private static func value(_ d: Data) -> Any? { try? JSONSerialization.jsonObject(with: d, options: .fragmentsAllowed) }
    private static func read<T: Decodable>(_ t: T.Type, _ d: Data) -> T? { try? JSONDecoder().decode(t, from: d) }

    /// What was looked at before is not looked at again: this runs after every change of a setting.
    private var known: [String: Bool] = [:]
    /// The rules of TermSecret, made when there is something new to look at, and let go of after the look.
    private var rules: [Regex<Substring>]?
    private enum Kind: String { case command, words, prose }
    private func secret(_ s: String, _ kind: Kind = .command) -> Bool {
        if s.isEmpty { return false }
        let id = kind.rawValue + s
        if let k = known[id] { return k }
        if known.count > 4000 { known = [:] }
        if rules == nil { rules = TermSecret.rules() }
        let here = switch kind {
        case .command: SyncSecret.inside(s) || TermSecret.isIn(SyncSecret.numberless(s), rules!)
        case .words: SyncSecret.inWords(s) || TermSecret.isIn(s, rules!)
        case .prose: SyncSecret.inProse(s)
        }
        let k = here || SecretScan.hasSecret(s) || CopySecret.masked(s) != nil
        known[id] = k
        return k
    }
    private func secret(words: String...) -> Bool { words.contains { secret($0, .words) } }

    // MARK: Reading

    func now() -> SyncNow {
        defer { rules = nil }
        var n = SyncNow()
        let d = UserDefaults.standard
        var look: [String: Data] = [:], keys: [String: Data] = [:], buddy: [String: Data] = [:]
        look["look.language"] = Self.json(Lang.current.rawValue)
        look["look.theme"] = AppSettings.load().theme.flatMap { Self.json($0) }
        let bar = MenuBarLook.load()
        look["look.bar"] = Self.json(["icon": bar.icon.rawValue, "numbers": bar.numbers, "styles": Dictionary(uniqueKeysWithValues: bar.styles.map { ($0.rawValue, $1.rawValue) })])
        look["look.terminal"] = d.string(forKey: "terminalTheme").flatMap { Self.json($0) }
        n.groups[.look] = look

        for id in HotkeyPrefs.ids {
            var b = HotkeyPrefs.binding(id).json(); b["on"] = HotkeyPrefs.isOn(id)
            keys["keys." + id] = Self.json(b)
        }
        keys["keys.flick"] = Self.json(FlickSign.isOn)
        n.groups[.keys] = keys

        let l = BuddySettings.look
        buddy["buddy.look"] = Self.json(["character": l.character.rawValue, "tint": l.tint])
        buddy["buddy.theme"] = Self.json(BuddySettings.theme.rawValue)
        buddy["buddy.strip"] = Self.json(["on": BuddySettings.info, "items": BuddySettings.infoItems.map(\.rawValue), "wait": BuddySettings.infoWait.map(\.rawValue).sorted(),
                                         "style": BuddySettings.infoStyle.rawValue, "draw": BuddySettings.infoDraw.rawValue])
        buddy["buddy.holidays"] = Self.json(BuddySettings.holidays)
        let cast = d.data(forKey: "buddy.personas")
        // Characters that cannot be read: the whole group waits rather than look empty.
        if cast == nil || Self.read([SavedCharacter].self, cast!) != nil {
            if cast == nil { n.blank.insert("cast") }
            for c in SavedCharacter.all {
                let key = "cast." + c.id
                if secret([c.name, c.personality, c.job, c.prompt].joined(separator: "\n"), .prose) { n.held.insert(key) } else { buddy[key] = Self.json(of: c) }
            }
            n.groups[.buddy] = buddy
        }

        let store = TermWindow.kept
        if !store.isLocked {
            var commands: [String: Data] = [:], servers: [String: Data] = [:]
            if !FileManager.default.fileExists(atPath: store.url.path) { n.blank.formUnion(["command", "folder", "server", "station"]) }
            for c in store.commands {
                if secret(c.text) || secret(words: c.name, c.group) { n.held.insert("command." + c.id) } else { commands["command." + c.id] = Self.json(of: c) }
            }
            for f in store.folders { if secret(words: f) { n.held.insert("folder." + f) } else { commands["folder." + f] = Self.json(f) } }
            for var s in store.servers {
                s.key = ""
                if secret(words: s.name, s.note, s.address, s.user) || s.user.contains(":") || secret(s.user + "@" + s.address) { n.held.insert("server." + s.id) } else { servers["server." + s.id] = Self.json(of: s) }
            }
            for g in store.groups { if ([g.name] + (g.names ?? [:]).values).contains(where: { secret($0, .words) }) || g.places.contains(where: { secret($0) }) { n.held.insert("station." + g.id) } else { servers["station." + g.id] = Self.json(of: g) } }
            n.groups[.commands] = commands; n.groups[.servers] = servers
        }
        return n
    }

    // MARK: Writing

    func apply(_ changes: [String: Data?]) {
        var servers: [TermServer] = [], commands: [TermCommand] = [], groups: [TermGroup] = [], folders: [String] = [], gone = Set<String>(), noFolders = Set<String>()
        var cast = SavedCharacter.all, castChanged = false, chords: [String: (HotkeyBinding, Bool)] = [:]
        for (key, v) in changes {
            let kind = SyncGroup.kind(key), id = String(key.dropFirst(kind.count + 1))
            guard let v else {   // only things in lists are ever removed
                switch kind {
                case "command", "server", "station": gone.insert(key)
                case "folder": noFolders.insert(id)
                case "cast": cast.removeAll { $0.id == id }; castChanged = true
                default: break
                }
                continue
            }
            switch kind {
            case "command": if let c = Self.read(TermCommand.self, v), c.id == id { commands.append(c) }
            case "server": if let s = Self.read(TermServer.self, v), s.id == id { servers.append(s) }
            case "station": if let g = Self.read(TermGroup.self, v), g.id == id { groups.append(g) }
            case "folder": folders.append(id)
            case "cast":
                guard let c = Self.read(SavedCharacter.self, v), c.id == id, c.isValid else { break }
                if let i = cast.firstIndex(where: { $0.id == id }) { cast[i] = c; castChanged = true } else if cast.count < SavedCharacter.most { cast.append(c); castChanged = true }
            case "keys":
                if id == "flick" { if let on = Self.value(v) as? Bool { doors.flick(on) } }
                else if HotkeyPrefs.ids.contains(id), let b = HotkeyPrefs.parse(Self.value(v)), let on = (Self.value(v) as? [String: Any])?["on"] as? Bool { chords[id] = (b, on) }
            case "buddy": apply(buddy: id, v)
            default: break
            }
        }
        if !chords.isEmpty { doors.keys(chords) }
        if castChanged { SavedCharacter.all = cast; doors.cast() }
        if !servers.isEmpty || !commands.isEmpty || !groups.isEmpty || !folders.isEmpty || !gone.isEmpty || !noFolders.isEmpty {
            // Commands in the order of their names: the other Mac's own order is not told.
            try? TermWindow.kept.follow(servers: servers.sorted { $0.name < $1.name }, commands: commands.sorted { $0.title < $1.title }, groups: groups.sorted { $0.name < $1.name },
                                        folders: folders, without: gone, withoutFolders: noFolders)
            TermWindow.relist()
        }
        // Last: another language loads the page again.
        for id in ["terminal", "bar", "theme", "language"] { if let v = changes["look." + id] ?? nil { apply(look: id, v) } }
    }

    private func apply(look id: String, _ v: Data) {
        let word = Self.value(v) as? String
        switch id {
        case "language": if let l = word.flatMap(Lang.init(rawValue:)) { doors.language(l) }
        case "theme": if let word, AppSettings.themes.contains(word) { doors.theme(word) }
        case "terminal": if let t = word.flatMap(TermTheme.init) { TermTheme.saved = t; TermWindow.restyle() }
        case "bar":
            guard let o = Self.value(v) as? [String: Any], let icon = (o["icon"] as? String).flatMap(MenuBarLook.Icon.init) else { return }
            var look = MenuBarLook([:], icon)
            look.numbers = o["numbers"] as? Bool ?? true
            for (p, s) in o["styles"] as? [String: String] ?? [:] { if let p = MenuBarLook.Part(rawValue: p), let s = MenuBarLook.Style(rawValue: s) { look.set(p, s) } }
            doors.bar(look)
        default: break
        }
    }
    private func apply(buddy id: String, _ v: Data) {
        guard let buddy = doors.buddy else { return }
        let o = Self.value(v)
        switch id {
        case "look":
            guard let o = o as? [String: Any], let c = (o["character"] as? String).flatMap(BuddyCharacter.init), let tint = o["tint"] as? Int else { return }
            buddy.set(look: BuddyLook(character: c, tint: BuddyArt.tints.contains(tint) ? tint : 0))
        case "theme": if let t = (o as? String).flatMap(BuddyTheme.init) { buddy.set(theme: t) }
        case "holidays": if let on = o as? Bool { buddy.set(holidays: on) }
        case "strip":
            guard let o = o as? [String: Any] else { return }
            if let i = o["items"] as? [String] { buddy.set(infoItems: i.compactMap(InfoItem.init)) }
            if let w = o["wait"] as? [String] { buddy.set(infoWait: Set(w.compactMap(InfoItem.init))) }
            if let s = (o["style"] as? String).flatMap(InfoStyle.init) { buddy.set(infoStyle: s) }
            if let d = (o["draw"] as? String).flatMap(InfoDraw.init) { buddy.set(infoDraw: d) }
            if let on = o["on"] as? Bool { buddy.set(info: on) }
        default: break
        }
    }

    // MARK: In words

    /// An item inside a line that already names its group: only its own name.
    static func name(_ key: String, _ v: Data?) -> String {
        guard SyncGroup.isList(key) else { return title(key, v) }
        let o = v.flatMap(value) as? [String: Any]
        let n = SyncGroup.kind(key) == "folder" ? String(key.dropFirst(7)) : ["name", "text"].lazy.compactMap { o?[$0] as? String }.first { !$0.isEmpty } ?? title(key, v)
        return n.count > 40 ? n.prefix(39) + "…" : n
    }
    /// What a line on the page is about.
    static func title(_ key: String, _ v: Data?) -> String {
        let id = String(key.dropFirst(SyncGroup.kind(key).count + 1))
        func named(_ en: String, _ vi: String, _ field: String...) -> String {
            let o = v.flatMap(value) as? [String: Any], n = field.lazy.compactMap { (o?[$0] as? String).flatMap { $0.isEmpty ? nil : $0 } }.first.map { $0.count > 40 ? $0.prefix(39) + "…" : $0 }
            return n.map { L("\(en) “\($0)”", "\(vi) “\($0)”") } ?? L(en, vi)
        }
        switch SyncGroup.kind(key) {
        case "command": return named("Command", "Lệnh", "name", "text")
        case "server": return named("Server", "Server", "name")
        case "station": return named("Server group", "Nhóm server", "name")
        case "cast": return named("Character", "Nhân vật", "name")
        case "folder": return L("Command group “\(id)”", "Nhóm lệnh “\(id)”")
        case "keys":
            return switch id {
            case HotkeyPrefs.open: L("Shortcut for Dev Buddy", "Phím mở Dev Buddy")
            case HotkeyPrefs.clip: L("Shortcut for the clipboard history", "Phím mở lịch sử sao chép")
            case HotkeyPrefs.translate: L("Shortcut for translating", "Phím dịch")
            case HotkeyPrefs.speak: L("Shortcut for reading aloud", "Phím đọc thành tiếng")
            case HotkeyPrefs.send: L("Shortcut for sending files", "Phím gửi tệp")
            case HotkeyPrefs.terminal: L("Shortcut for Terminal", "Phím mở Terminal")
            case HotkeyPrefs.palette: L("Shortcut for finding commands", "Phím tìm nhanh")
            default: L("Opening with ⌥⌘", "Mở nhanh bằng ⌥⌘")
            }
        default:
            return switch key {
            case "look.language": L("Language", "Ngôn ngữ")
            case "look.theme": L("Theme", "Giao diện")
            case "look.bar": L("Menu bar", "Thanh menu")
            case "look.terminal": L("Terminal colours", "Màu của Terminal")
            case "buddy.look": L("The buddy's look", "Hình nhân vật")
            case "buddy.theme": L("The buddy's windows", "Cửa sổ của nhân vật")
            case "buddy.strip": L("Strip of numbers", "Dải số liệu")
            default: L("Holiday looks", "Trang phục ngày lễ")
            }
        }
    }
}
