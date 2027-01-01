import AppKit

/// The Station, which a new tab shows: the groups of servers and the servers, the keys and the person's commands, a page each.
/// One field finds in the page. Return opens the line that is lit; Cmd-click picks several servers to open side by side or to
/// keep as a group.
final class TermStart: NSView, NSTextFieldDelegate {
    enum Goal: Equatable { case place(TermSession.Kind), group(TermGroup), key(String) }
    var onOpen: ([TermSession.Kind]) -> Void = { _ in }, onGroup: (TermGroup) -> Void = { _ in }, onFiles: ((TermSession.Kind) -> Void)?
    /// `onNewGroup`: with these in it already. `onEditGroup`: its name and its servers. `onJoin`: this server into that group.
    var onNewGroup: ([String]) -> Void = { _ in }, onEditGroup: (TermGroup) -> Void = { _ in }, onJoin: (TermSession.Kind, TermGroup) -> Void = { _, _ in }
    var onRemoveGroup: (TermGroup) -> Void = { _ in }, onDrag: (TermSession.Kind, NSEvent) -> Void = { _, _ in }
    var onServer: (TermServer?) -> Void = { _ in }, onRemoveServer: (TermServer) -> Void = { _ in }, onServerWith: (String) -> Void = { _ in }
    /// Whether a password is kept for a name of ~/.ssh/config, which has no form of its own; and to forget it.
    var hasPass: (TermSession.Kind) -> Bool = { _ in false }, onForget: (TermSession.Kind) -> Void = { _ in }
    /// Key files whose password is kept.
    var hasPhrase: (String) -> Bool = { _ in false }, onForgetKey: (String) -> Void = { _ in }
    /// A key the app looks after, and the way to be rid of it once no server uses it.
    var isOwn: (String) -> Bool = { _ in false }, onRemoveKey: (String) -> Void = { _ in }
    var onAddCommand: () -> Void = {}
    /// To the library on the panel, with what was searched for here.
    var onLibrary: (String) -> Void = { _ in }
    /// The person's commands.
    let deck: TermDeck
    private var isDeck: Bool { shelf == .commands }
    private(set) var shelf = TermShelf.servers
    /// The tab that what is chosen goes into, by name.
    var joining: String? { didSet { if joining != oldValue { mark() } } }
    var counts: [TermShelf: Int] { [.servers: places.count, .keys: keys.count, .commands: commands.count] }
    private var keys: [String] = [], commands: [TermCommand] = []
    private let look: FormLook, field = NSTextField(), box: FormBox, scroll = NSScrollView(), list = TermList(), none = NSTextField(labelWithString: "")
    private let foot = NSView(), count = NSTextField(labelWithString: ""), hint: NSTextField
    private var go: FormButton!, clear: FormButton!, keep: FormButton!, add: FormButton!, gather: FormButton!, more: FormButton!
    /// Servers that a tab is on its way to.
    var connecting: Set<String> = [] { didSet { if connecting != oldValue { rows.forEach(busy) } } }
    /// Servers that do not answer a tab just now, and those a tab has lost.
    var silent: Set<String> = [] { didSet { if silent != oldValue { rows.forEach(busy) } } }
    var lost: Set<String> = [] { didSet { if lost != oldValue { rows.forEach(busy) } } }
    private func busy(_ r: TermStartRow) { if case .place(let k)? = r.goal { r.silent = silent.contains(k.id); r.lost = lost.contains(k.id); r.busy = connecting.contains(k.id) || r.silent } }
    private var places: [TermSession.Kind] = [], recent: [String] = [], groups: [TermGroup] = []
    private var lines: [(head: NSView?, row: TermStartRow?)] = [], picked: [TermSession.Kind] = [], at = 0
    private var rows: [TermStartRow] { lines.compactMap(\.row) }

    init(_ look: FormLook) {
        self.look = look
        box = FormBox(field, look)
        hint = NSTextField(labelWithString: L("⌘-click to pick several and open them side by side", "Giữ ⌘ và bấm để chọn nhiều, mở cạnh nhau"))
        deck = TermDeck(look, types: false)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = look.font(13); field.textColor = look.ink
        field.cell?.isScrollable = true; field.cell?.wraps = false; field.cell?.usesSingleLineMode = true
        field.delegate = self
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        for t in [none, hint, count] { t.font = look.font(12); t.textColor = look.quiet }
        none.stringValue = L("Nothing by that name.", "Không có gì tên như vậy.")
        count.textColor = look.ink; count.font = look.font(13, .medium)
        go = FormButton("", .primary, look) { [weak self] in self?.openPicked() }
        clear = FormButton(L("Clear", "Bỏ chọn"), .plain, look) { [weak self] in self?.picked = []; self?.mark() }
        keep = FormButton(L("Save as a group", "Lưu thành nhóm"), .plain, look) { [weak self] in if let self { self.onNewGroup(self.picked.map(\.id)) } }
        for v in [count, clear, keep, go] as [NSView] { foot.addSubview(v) }
        add = FormButton("", .plain, look, icon: "plus") { [weak self] in guard let self else { return }; if self.shelf == .servers { self.onServer(nil) } else { self.onAddCommand() } }
        gather = FormButton("", .plain, look, icon: "square.grid.2x2") { [weak self] in self?.onNewGroup([]) }
        gather.setAccessibilityLabel(L("New group of servers", "Nhóm server mới")); gather.hint(L("Servers that open together with one click", "Các server mở cùng nhau bằng một lần bấm"), look)
        more = FormButton(TermAside.library.name, .plain, look, icon: TermAside.library.icon) { [weak self] in self?.onLibrary("") }
        more.hint(L("Ready commands, on the panel at the right", "Lệnh có sẵn, ở khung bên phải"), look)
        deck.onLibrary = { [weak self] in self?.onLibrary($0) }
        dress()
        for v in [add, gather, more, box, deck, scroll, none, hint, foot] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    func focus() { window?.makeFirstResponder(field); box.focused = true }

    func turn(to s: TermShelf) {
        guard s != shelf else { return }
        shelf = s; field.stringValue = ""; picked = []
        deck.find("")
        dress(); fill(); scroll.contentView.scroll(to: .zero)
        TermMotion.turn(scroll)
    }
    /// The one before it, in other colours or words.
    func follow(_ old: TermStart) { joining = old.joining; turn(to: old.shelf); field.stringValue = old.field.stringValue; picked = old.picked; fill() }
    private func dress() {
        let find = switch shelf {
        case .servers: L("Find server or group", "Tìm server hoặc nhóm")
        case .keys: L("Find a key", "Tìm key")
        case .commands: L("Find a command, e.g. docker", "Tìm lệnh, VD: docker")
        }
        field.placeholderAttributedString = NSAttributedString(string: find, attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        field.setAccessibilityLabel(find)
        add.isHidden = shelf == .keys; more.isHidden = !isDeck; gather.isHidden = shelf != .servers
        add.setAccessibilityLabel(shelf == .servers ? L("Add a server", "Thêm server") : L("Add a command", "Thêm lệnh"))
        needsLayout = true
    }
    /// How wide a button with this on it is.
    private func wide(_ s: String) -> CGFloat { max(76, (s as NSString).size(withAttributes: [.font: look.font(13, .medium)]).width + 32).rounded(.up) }
    private func name(_ b: FormButton, _ s: String) { if b.title != s { b.title = s; b.invalidateIntrinsicContentSize(); b.needsDisplay = true } }
    func show(_ places: [TermSession.Kind], recent: [String], groups: [TermGroup], keys: [String], commands: [TermCommand], folders: [String]) {
        self.places = places; self.recent = recent; self.groups = groups; self.keys = keys; self.commands = commands
        deck.show(commands, folders: folders)
        picked = picked.filter { p in p == .local || places.contains(p) }
        fill()
    }

    private func fill() {
        let words = field.stringValue.trimmingCharacters(in: .whitespaces)
        func fits(_ s: String) -> Bool { TermRecipe.found(words, in: s) }
        for l in lines { l.head?.removeFromSuperview(); l.row?.removeFromSuperview() }
        lines = []
        func head(_ s: String, _ icon: String) {
            let h = NSStackView(views: [NSImageView(image: look.icon(icon, 12, look.ink) ?? NSImage()), { let t = NSTextField(labelWithString: s); t.font = look.font(13.5, .semibold); t.textColor = look.ink; return t }()])
            h.spacing = 8
            lines.append((h, nil)); list.addSubview(h)
        }
        /// A section that folds. False: it is folded, and its lines stay out.
        func fold(_ s: String, _ icon: String, _ name: String, _ n: Int) -> Bool {
            let key = "station/" + name, open = TermFolds.saved().isOpen(key, searching: !words.isEmpty)
            guard words.isEmpty else { head(s, icon); return true }
            let h = TermFoldHead(s, key: key, says: "\(n)", open: open, look) { [weak self] in
                guard let self else { return }
                var f = TermFolds.saved(); f.turn(key); f.save()
                TermFoldHead.fold(in: self.list) { self.fill(); self.layoutSubtreeIfNeeded() }
            }
            h.identifier = .init("head " + key)
            lines.append((h, nil)); list.addSubview(h)
            return open
        }
        func row(_ goal: Goal, _ title: String, _ detail: String, _ icon: String, tools: [(String, String, () -> Void)] = [], missing: String = "", says: String? = nil, menu: [TermDeed] = []) {
            let r = TermStartRow(title, detail: detail, icon: icon, tools: tools, missing: missing, says: says, menu: menu, look)
            r.goal = goal; busy(r)
            switch goal { case .place(let k): r.identifier = .init("place " + k.id); case .group(let g): r.identifier = .init("group " + g.id); case .key(let k): r.identifier = .init("key " + k) }
            r.onPress = { [weak self, weak r] flags in
                guard let self, let r else { return }
                if flags.contains(.command), case .place(let k) = goal { self.pick(k) } else { self.at = self.rows.firstIndex { $0 === r } ?? 0; self.open(goal) }
            }
            if case .place(let k) = goal { r.onDrag = { [weak self] e in self?.onDrag(k, e) } }
            lines.append((nil, r)); list.addSubview(r)
        }
        func place(_ k: TermSession.Kind) {
            var about = ""
            if case .saved(let s) = k { about = s.place }
            row(.place(k), k.server ?? L("This Mac", "Máy này"), about, k == .local ? "laptopcomputer" : "server.rack",
                tools: k == .local ? [] : own(k) + (onFiles.map { f in [("folder", L("Files", "Xem file"), { f(k) })] } ?? []), menu: menu(k))
        }
        func own(_ k: TermSession.Kind) -> [(String, String, () -> Void)] {
            guard case .saved(let s) = k else { return [] }
            return [("trash", L("Remove", "Xoá"), { [weak self] in self?.onRemoveServer(s) }), ("pencil", L("Edit", "Sửa"), { [weak self] in self?.onServer(s) })]
        }
        deck.isHidden = !isDeck; scroll.isHidden = isDeck
        defer {
            // The first place, not a group: Return alone opens this Mac, and never several servers by surprise.
            at = rows.firstIndex { if case .group = $0.goal { false } else { true } } ?? (words.isEmpty ? -1 : 0)
            none.isHidden = isDeck || !rows.isEmpty
            none.stringValue = words.isEmpty && shelf == .keys
                ? L("No keys in ~/.ssh. To make one: Library on the panel at the right, SSH.", "Chưa có key trong ~/.ssh. Muốn tạo: Thư viện ở khung bên phải, mục SSH.") : L("Nothing by that name.", "Không có gì tên như vậy.")
            mark(); needsLayout = true
        }
        switch shelf {
        case .servers: break
        case .keys:
            for k in keys where fits(k) {
                let used = places.filter { if case .saved(let s) = $0 { s.key == k } else { false } }.compactMap(\.server)
                row(.key(k), (k as NSString).lastPathComponent, used.isEmpty ? isOwn(k) ? L("Kept by Dev Buddy, not in use", "Dev Buddy giữ, chưa server nào dùng") : (k as NSString).deletingLastPathComponent : used.joined(separator: ", "), "key",
                    tools: (used.isEmpty && isOwn(k) ? [("trash", L("Remove this key", "Xoá key này"), { [weak self] in self?.onRemoveKey(k) })] : []) + (hasPhrase(k) ? [("key.slash", L("Forget its password", "Quên mật khẩu của key"), { [weak self] in self?.onForgetKey(k) })] : []) + [("folder", L("Show in Finder", "Hiện trong Finder"), { Self.reveal(k) }), ("plus", L("Add a server with this key", "Thêm server dùng key này"), { [weak self] in self?.onServerWith(k) })])
            }
            return
        case .commands: return deck.find(words)
        }
        let mac = fits(L("This Mac", "Máy này")) || fits("local")
        let found = places.filter { fits($0.server ?? "") }, latest = recent.compactMap { id in found.first { $0.id == id } }.prefix(5)
        let near = (mac ? [.local] : []) + latest
        // The groups, over everything else.
        let some = groups.filter { g in fits(g.name) || words.count > 1 && g.found(in: places).contains { fits($0.server ?? "") } }
        if !some.isEmpty, fold(L("Server groups", "Nhóm server"), "square.grid.2x2", "groups", some.count) {
            for g in some {
                let all = [.local] + places, names = g.found(in: all).map { $0.server ?? L("This Mac", "Máy này") }, gone = g.missing(from: all).map(g.name(ofMissing:))
                row(.group(g), g.name, (gone.isEmpty ? g.count + " · " : "") + names.joined(separator: ", "), "square.grid.2x2",
                    tools: [("trash", L("Remove", "Xoá"), { [weak self] in self?.onRemoveGroup(g) }), ("pencil", L("Edit", "Sửa"), { [weak self] in self?.onEditGroup(g) })],
                    missing: gone.isEmpty ? "" : L("Missing \(gone.joined(separator: ", "))", "Thiếu \(gone.joined(separator: ", "))"),
                    says: ([g.name] + names).joined(separator: "\n"), menu: menu(g))
            }
        }
        if !near.isEmpty, latest.isEmpty && some.isEmpty || fold(L("Recent", "Gần đây"), "clock", "recent", near.count) { near.forEach(place) }
        let rest = found.filter { k in !latest.contains(k) }
        if !rest.isEmpty, fold(latest.isEmpty ? L("Servers", "Server") : L("Other servers", "Server khác"), "server.rack", "servers", rest.count) { rest.forEach(place) }
    }
    private func menu(_ g: TermGroup) -> [TermDeed] {
        [TermDeed(name: L("Open", "Mở"), icon: "arrow.up.forward.square") { [weak self] in self?.onGroup(g) },
         TermDeed(name: L("Edit", "Sửa nhóm"), icon: "pencil") { [weak self] in self?.onEditGroup(g) },
         TermDeed(name: L("Remove the group", "Xoá nhóm"), icon: "trash", apart: true) { [weak self] in self?.onRemoveGroup(g) }]
    }
    private func menu(_ k: TermSession.Kind) -> [TermDeed] {
        var all = [TermDeed(name: L("Open", "Mở"), icon: "arrow.up.forward.square") { [weak self] in self?.onOpen([k]) }]
        if k != .local, let onFiles { all.append(TermDeed(name: L("Files", "Xem file"), icon: "folder") { onFiles(k) }) }
        all.append(TermDeed(name: L("Add to a group…", "Thêm vào nhóm…"), icon: "square.grid.2x2", apart: true) { [weak self] in self?.askGroup(k) })
        if case .saved(let s) = k {
            all.append(TermDeed(name: L("Edit", "Sửa server"), icon: "pencil") { [weak self] in self?.onServer(s) })
            all.append(TermDeed(name: L("Remove", "Xoá server"), icon: "trash", apart: true) { [weak self] in self?.onRemoveServer(s) })
        } else if hasPass(k) {
            all.append(TermDeed(name: L("Forget the password", "Quên mật khẩu"), icon: "key.slash", apart: true) { [weak self] in self?.onForget(k) })
        }
        return all
    }
    /// The groups it can go into, where its own menu was. Those that have it are ticked. The list does not scroll, so it stops at twenty.
    private func askGroup(_ k: TermSession.Kind) {
        guard groups.isEmpty == false else { return onNewGroup([k.id]) }
        guard let r = rows.first(where: { $0.goal == .place(k) }) else { return }
        var list = groups.prefix(20).map { g in
            let has = g.places.contains(k.id)
            return TermChoiceItem(title: g.name, detail: g.count, icon: "square.grid.2x2", on: has) { [weak self] in if !has { self?.onJoin(k, g) } }
        }
        list.append(TermChoiceItem(title: L("New group", "Nhóm mới"), icon: "plus", apart: true) { [weak self] in self?.onNewGroup([k.id]) })
        TermMenu.open(list, under: r, at: r.asked, look)
    }
    /// It is seen: out of its fold, and in sight. What was picked for a group is no longer needed.
    func reveal(group id: String) {
        picked = []
        reveal("station/groups") { if case .group(let g) = $0 { g.id == id } else { false } }
    }
    func reveal(place id: String) { reveal("station/servers") { if case .place(let k) = $0 { k.id == id } else { false } } }
    /// What is searched for stays, unless it hides the very thing.
    private func reveal(_ fold: String, _ it: (Goal) -> Bool) {
        guard shelf == .servers else { return }
        func row() -> TermStartRow? { rows.first { $0.goal.map(it) ?? false } }
        if row() == nil {
            field.stringValue = ""
            var f = TermFolds.saved(); f.forget(fold); f.save()
        }
        fill(); layoutSubtreeIfNeeded()
        if let r = row() { r.scrollToVisible(r.bounds.insetBy(dx: 0, dy: -40)); TermMotion.tap(r) }
    }
    private static func reveal(_ key: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: (key as NSString).expandingTildeInPath)]) }
    private func mark() {
        for (i, r) in rows.enumerated() {
            r.lit = i == at
            if case .place(let k) = r.goal { r.on = picked.contains(k) }
        }
        let n = picked.count
        foot.isHidden = n == 0; hint.isHidden = n > 0 || (shelf == .servers ? places.isEmpty : shelf == .keys)
        hint.stringValue = switch shelf {
        case .servers where joining != nil: L("Goes into the tab “\(joining!)”", "Sẽ vào tab “\(joining!)”")
        case .servers, .keys: L("⌘-click to pick several and open them side by side", "Giữ ⌘ và bấm để chọn nhiều, mở cạnh nhau")
        case .commands: L("In a terminal: the panel at the top right, or \(TermKeys.label(.commands))", "Trong terminal: bấm nút góc trên bên phải, hoặc \(TermKeys.label(.commands))")
        }
        count.stringValue = L("\(n) picked", "Đã chọn \(n)")
        go.setAccessibilityLabel(n == 1 ? L("Open", "Mở") : L("Open \(n) side by side", "Mở \(n) màn cạnh nhau"))
        keep.isHidden = n < TermGroup.fewest
        needsLayout = true
    }
    private func pick(_ k: TermSession.Kind) {
        if let i = picked.firstIndex(of: k) { picked.remove(at: i) } else if picked.count < TermTiling.most { picked.append(k) } else { NSSound.beep() }
        mark()
    }
    private func openPicked() { let p = picked; picked = []; if !p.isEmpty { onOpen(p) } }
    private func open(_ g: Goal) {
        switch g {
        case .place(let k): onOpen([k])
        case .group(let g): onGroup(g)
        case .key(let k): Self.reveal(k)
        }
    }

    func controlTextDidChange(_ n: Notification) { fill() }
    func controlTextDidEndEditing(_ n: Notification) { box.focused = false }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if isDeck {
            switch s {
            case #selector(NSResponder.moveDown(_:)): deck.focusFirst()
            case #selector(NSResponder.insertNewline(_:)): if !deck.words.isEmpty { deck.pressFirst() }
            case #selector(NSResponder.cancelOperation(_:)): field.stringValue = ""; fill()
            default: return false
            }
            return true
        }
        let all = rows
        func to(_ i: Int) { guard !all.isEmpty else { return }; at = (i + all.count) % all.count; mark(); layoutSubtreeIfNeeded(); all[at].scrollToVisible(all[at].bounds.insetBy(dx: 0, dy: -8)) }
        func step(_ dx: Int, _ dy: Int) { if at < 0 { to(0) } else if let i = TermTiling.next(from: at, dx: dx, dy: dy, in: all.map(\.frame)) { to(i) } else if dx != 0 { to(at + dx) } }
        switch s {
        case #selector(NSResponder.moveDown(_:)): step(0, 1)
        case #selector(NSResponder.moveUp(_:)): step(0, -1)
        // Along the row, as long as there are no words to move in.
        case #selector(NSResponder.moveRight(_:)) where field.stringValue.isEmpty: step(1, 0)
        case #selector(NSResponder.moveLeft(_:)) where field.stringValue.isEmpty: step(-1, 0)
        case #selector(NSResponder.cancelOperation(_:)): if picked.isEmpty { field.stringValue = ""; fill() } else { picked = []; mark() }
        case #selector(NSResponder.insertNewline(_:)):
            if !picked.isEmpty { openPicked() } else if all.indices.contains(at), let g = all[at].goal { open(g) }
        default: return false
        }
        return true
    }
    /// Cmd-Return picks the lit line, for those who keep to the keyboard; Ctrl-Return asks what else can be done with it.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.keyCode == 36, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .control, field.currentEditor() != nil, !isDeck, rows.indices.contains(at), rows[at].openMenu() { return true }
        if e.keyCode == 36, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, field.currentEditor() != nil, rows.indices.contains(at), case .place(let k) = rows[at].goal { pick(k); return true }
        return super.performKeyEquivalent(with: e)
    }

    override func layout() {
        super.layout()
        let w = min(980, bounds.width - 40), x = ((bounds.width - w) / 2).rounded(), top: CGFloat = 20
        // Beside the field; where that would leave it too short, the library goes: it is a page of the panel anyway.
        // In a narrow window the signs on the buttons say the rest.
        var room: CGFloat = 12, names = (add: shelf == .servers ? L("Add a server", "Thêm server") : L("Add a command", "Thêm lệnh"), gather: L("New group", "Nhóm mới"))
        if shelf == .servers, w - wide(names.add) - wide(names.gather) - 40 < 200 { names = (L("Server", "Server"), L("Group", "Nhóm")); room = 0 }
        name(add, names.add); name(gather, names.gather)
        let last = add.isHidden ? 0 : wide(names.add) + room, first = gather.isHidden ? 0 : wide(names.gather) + room, a = (last > 0 ? last + 8 : 0) + (first > 0 ? first + 8 : 0), l = more.intrinsicContentSize.width + 8
        let both = isDeck && w - a - l >= 180
        more.isHidden = !both
        box.frame = NSRect(x: x, y: top, width: w - a - (both ? l : 0), height: 36)
        more.frame = NSRect(x: box.frame.maxX + 8, y: top, width: l - 8, height: 36)
        add.frame = NSRect(x: x + w - last, y: top, width: last, height: 36)
        gather.frame = NSRect(x: x + w - a + 8, y: top, width: first, height: 36)
        let low: CGFloat = 52
        scroll.frame = NSRect(x: x - 8, y: top + 46, width: w + 16, height: max(0, bounds.height - top - 46 - low))
        deck.frame = NSRect(x: x, y: top + 48, width: w, height: max(0, bounds.height - top - 48 - low))
        // Cards, as many beside each other as there is room for.
        let gap: CGFloat = 10
        func across(_ least: CGFloat) -> (Int, CGFloat) { let n = max(1, Int((w + gap) / (least + gap))); return (n, ((w - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)) }
        // A group is wider: it names its servers.
        let usual = across(230), broad = across(320)
        var y: CGFloat = 0, col = 0
        for l in lines {
            if let h = l.head {
                if col > 0 { y += TermStartRow.height + gap; col = 0 }
                if y > 0 { y += 6 }
                if h is TermFoldHead { h.frame = NSRect(x: 8, y: y, width: w, height: TermFoldHead.height); y += TermFoldHead.height + 4 } else { h.frame = NSRect(origin: NSPoint(x: 16, y: y + 8), size: h.fittingSize); y += 36 }
            }
            if let r = l.row {
                let (n, each) = if case .group = r.goal { broad } else { usual }
                r.frame = NSRect(x: 8 + CGFloat(col) * (each + gap), y: y, width: each, height: TermStartRow.height)
                col += 1; if col == n { col = 0; y += TermStartRow.height + gap }
            }
        }
        if col > 0 { y += TermStartRow.height + gap }
        list.frame = NSRect(x: 0, y: 0, width: w + 16, height: y + 4)
        none.frame = NSRect(x: x + 8, y: top + 56, width: w, height: 18)
        hint.frame = NSRect(x: x + 8, y: bounds.height - 34, width: w, height: 18)
        foot.frame = NSRect(x: x, y: bounds.height - 44, width: w, height: 34)
        // From the right: open, keep, clear; in a narrow window the button alone says how many.
        let k = keep.isHidden ? 0 : keep.intrinsicContentSize.width + 8, c = clear.intrinsicContentSize.width + 8, all = picked.count
        let whole = L("Open \(all) side by side", "Mở \(all) màn cạnh nhau")
        name(go, all < 2 ? L("Open", "Mở") : w - wide(whole) - k - c < 84 ? L("Open \(all)", "Mở \(all) màn") : whole)
        let g = go.intrinsicContentSize.width
        go.frame = NSRect(x: w - g, y: 1, width: g, height: 32); keep.frame = NSRect(x: w - g - k, y: 1, width: max(0, k - 8), height: 32)
        clear.frame = NSRect(x: w - g - k - c, y: 1, width: c - 8, height: 32)
        count.isHidden = w - g - k - c < 84
        count.frame = NSRect(x: 8, y: 8, width: max(0, w - g - k - c - 16), height: 18)
    }
}

/// A card of that page: what it is, and a word more under it. What else can be done with it is on buttons that come with the pointer,
/// and on a right click.
final class TermStartRow: NSView {
    var goal: TermStart.Goal? { didSet { needsDisplay = true } }
    var onPress: (NSEvent.ModifierFlags) -> Void = { _ in }, onDrag: ((NSEvent) -> Void)?
    var lit = false { didSet { if lit != oldValue { needsDisplay = true; showTools() } } }
    var on = false { didSet { if on != oldValue { needsDisplay = true }; setAccessibilitySelected(on) } }
    /// A tab is connecting to it.
    var busy = false { didSet { if busy != oldValue { spin.turns = busy; if busy { addSubview(spin); spin.frame = NSRect(x: 20, y: 20, width: 16, height: 16) }; setAccessibilityValue(busy ? (silent ? TermStand.waiting : .connecting).words : ""); needsDisplay = true } } }
    /// It is busy because the server does not answer; a tab has lost it.
    var silent = false { didSet { if silent != oldValue { needsDisplay = true } } }
    var lost = false { didSet { if lost != oldValue { setAccessibilityValue(lost ? TermStand.lost.words : ""); needsDisplay = true } } }
    private let spin = TermSpin()
    private let look: FormLook, title: String, about: String, icon: String, missing: String, says: Bool, offers: [TermDeed]
    /// Where the menu was asked for; nil: from the keyboard.
    private(set) var asked: NSPoint?
    private var tools: [FormButton] = []
    private var hovering = false { didSet { needsDisplay = true; showTools() } }

    init(_ title: String, detail: String, icon: String, tools: [(String, String, () -> Void)], missing: String = "", says: String? = nil, menu: [TermDeed] = [], _ look: FormLook) {
        self.missing = missing; self.says = says != nil; offers = menu
        self.title = title; about = detail; self.icon = icon; self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        self.tools = tools.map { name, help, run in
            let b = FormButton("", .link, look, icon: name, run: run)
            b.hint(help, look); b.setAccessibilityLabel(help + ", " + title); b.isHidden = true
            addSubview(b)
            return b
        }
        hint(says ?? title, look)
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel([title, missing, detail].filter { !$0.isEmpty }.joined(separator: ", "))
        setAccessibilityCustomActions(menu.isEmpty ? tools.map { t in NSAccessibilityCustomAction(name: t.1) { t.2(); return true } } : menu.map { t in NSAccessibilityCustomAction(name: t.name) { t.run(); return true } })
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func accessibilityPerformPress() -> Bool { onPress([]); return true }
    override func rightMouseDown(with e: NSEvent) { if !openMenu(at: convert(e.locationInWindow, from: nil)) { super.rightMouseDown(with: e) } }
    override func accessibilityPerformShowMenu() -> Bool { openMenu() }
    @discardableResult
    func openMenu(at p: NSPoint? = nil) -> Bool {
        guard !offers.isEmpty else { return false }
        asked = p ?? NSPoint(x: 56, y: bounds.height - 6)
        TermMenu.open(offers.map { a in TermChoiceItem(title: a.name, icon: a.icon, apart: a.apart, run: a.run) }, under: self, at: asked, look)
        return true
    }
    override func mouseDown(with e: NSEvent) {
        if e.modifierFlags.contains(.control), !offers.isEmpty { return rightMouseDown(with: e) }
        if window?.isDrag(e) == true { onDrag?(e) } else { TermMotion.tap(self); onPress(e.modifierFlags) }
    }
    private func showTools() { for b in tools { b.isHidden = !(hovering || lit) } }
    override func layout() { super.layout(); for (i, b) in tools.enumerated() { b.frame = NSRect(x: bounds.width - 36 - CGFloat(i) * 30, y: 15, width: 28, height: 26) } }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small + 3, 11), p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        look.shade(on ? 0.14 : lit || hovering ? 0.09 : 0.045).setFill(); p.fill()
        (on ? look.accent : look.shade(lit ? 0.32 : 0.13)).setStroke(); p.lineWidth = on ? 2 : 1; p.stroke()
        let hue: FormLook.Hue = switch goal { case .place(let k): k == .local ? .plain : .server; case .group: .group; case .key: .key; case nil: .plain }
        let tile = NSRect(x: 11, y: 11, width: 34, height: 34)
        (on ? look.accent : look.tile(hue)).setFill(); NSBezierPath(roundedRect: tile, xRadius: min(look.small, 9), yRadius: min(look.small, 9)).fill()
        let detail = silent ? L("Does not answer, waiting…", "Chưa trả lời, đang chờ…") : busy ? L("Connecting…", "Đang kết nối…") : about, missing = lost && !busy ? L("Connection lost", "Mất kết nối") : missing
        if !busy || on { look.put(on ? "checkmark" : icon, 14, on ? look.onAccent : look.hue(hue), in: tile) }
        func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ c: NSColor, _ cut: NSLineBreakMode = .byTruncatingMiddle) -> NSAttributedString {
            let st = NSMutableParagraphStyle(); st.lineBreakMode = cut
            return NSAttributedString(string: s, attributes: [.font: look.font(size, weight), .foregroundColor: c, .paragraphStyle: st])
        }
        let room = max(0, bounds.width - 56 - (hovering || lit ? 10 + CGFloat(tools.count) * 30 : 12))
        let t = text(title, 13.5, .medium, look.ink), h = t.size().height
        t.draw(in: NSRect(x: 56, y: detail.isEmpty ? ((bounds.height - h) / 2).rounded() : 11, width: room, height: h))
        guard !missing.isEmpty else {
            if !detail.isEmpty { text(detail, 12, .regular, look.quiet, says ? .byTruncatingTail : .byTruncatingMiddle).draw(in: NSRect(x: 56, y: 30, width: room, height: 16)) }
            return
        }
        // Who is missing comes first, with a sign of its own.
        look.put("exclamationmark.triangle", 11, look.warn, in: NSRect(x: 56, y: 31, width: 14, height: 14))
        let m = text(missing, 12, .medium, look.warn, .byTruncatingTail), wide = min(m.size().width + 1, room - 18)
        m.draw(in: NSRect(x: 74, y: 30, width: wide, height: 16))
        let rest = room - 18 - wide - 10
        if rest > 40 { text(detail, 12, .regular, look.quiet, .byTruncatingTail).draw(in: NSRect(x: 74 + wide + 10, y: 30, width: rest, height: 16)) }
    }
    static let height: CGFloat = 56
}
