import AppKit

/// The Station, which a new tab shows: the servers and saved groups, the keys and the person's commands, a page each.
/// One field finds in the page. Return opens the line that is lit; Cmd-click picks several servers to open side by side.
final class TermStart: NSView, NSTextFieldDelegate {
    enum Goal: Equatable { case place(TermSession.Kind), group(TermGroup, Int), key(String) }
    var onOpen: ([TermSession.Kind]) -> Void = { _ in }, onGroup: (TermGroup) -> Void = { _ in }, onFiles: ((TermSession.Kind) -> Void)?
    var onRemoveGroup: (TermGroup) -> Void = { _ in }, onDrag: (TermSession.Kind, NSEvent) -> Void = { _, _ in }
    var onServer: (TermServer?) -> Void = { _ in }, onRemoveServer: (TermServer) -> Void = { _ in }, onServerWith: (String) -> Void = { _ in }
    var onAddCommand: () -> Void = {}, onFolder: () -> Void = {}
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
    private var go: FormButton!, clear: FormButton!, add: FormButton!, folder: FormButton!, more: FormButton!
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
        for v in [count, clear, go] as [NSView] { foot.addSubview(v) }
        add = FormButton("", .plain, look, icon: "plus") { [weak self] in guard let self else { return }; if self.shelf == .servers { self.onServer(nil) } else { self.onAddCommand() } }
        folder = FormButton(L("New group", "Nhóm mới"), .plain, look, icon: "folder.badge.plus") { [weak self] in self?.onFolder() }
        more = FormButton(TermAside.library.name, .plain, look, icon: TermAside.library.icon) { [weak self] in self?.onLibrary("") }
        more.toolTip = L("Ready commands, on the panel at the right", "Lệnh có sẵn, ở khung bên phải")
        deck.onLibrary = { [weak self] in self?.onLibrary($0) }
        dress()
        for v in [add, folder, more, box, deck, scroll, none, hint, foot] as [NSView] { addSubview(v) }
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
        case .servers: L("Find a server or a group", "Tìm server hoặc nhóm")
        case .keys: L("Find a key", "Tìm key")
        case .commands: L("Find a command, e.g. docker", "Tìm lệnh, VD: docker")
        }
        field.placeholderAttributedString = NSAttributedString(string: find, attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        field.setAccessibilityLabel(find)
        add.isHidden = shelf == .keys; more.isHidden = !isDeck; folder.isHidden = !isDeck
        add.title = shelf == .servers ? L("Add a server", "Thêm server") : L("Add a command", "Thêm lệnh")
        add.setAccessibilityLabel(add.title); add.invalidateIntrinsicContentSize()
    }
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
        func row(_ goal: Goal, _ title: String, _ detail: String, _ icon: String, tools: [(String, String, () -> Void)] = []) {
            let r = TermStartRow(title, detail: detail, icon: icon, tools: tools, look)
            r.goal = goal
            switch goal { case .place(let k): r.identifier = .init("place " + k.id); case .group(let g, _): r.identifier = .init("group " + g.id); case .key(let k): r.identifier = .init("key " + k) }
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
                tools: k == .local ? [] : own(k) + (onFiles.map { f in [("folder", L("Files", "Xem file"), { f(k) })] } ?? []))
        }
        func own(_ k: TermSession.Kind) -> [(String, String, () -> Void)] {
            guard case .saved(let s) = k else { return [] }
            return [("trash", L("Remove…", "Xoá…"), { [weak self] in self?.onRemoveServer(s) }), ("pencil", L("Edit…", "Sửa…"), { [weak self] in self?.onServer(s) })]
        }
        deck.isHidden = !isDeck; scroll.isHidden = isDeck
        defer {
            at = 0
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
                row(.key(k), (k as NSString).lastPathComponent, used.isEmpty ? (k as NSString).deletingLastPathComponent : used.joined(separator: ", "), "key",
                    tools: [("folder", L("Show in Finder", "Hiện trong Finder"), { Self.reveal(k) }), ("plus", L("Add a server with this key", "Thêm server dùng key này"), { [weak self] in self?.onServerWith(k) })])
            }
            return
        case .commands: return deck.find(words)
        }
        let mac = fits(L("This Mac", "Máy này")) || fits("local")
        let found = places.filter { fits($0.server ?? "") }, latest = recent.compactMap { id in found.first { $0.id == id } }.prefix(5)
        let near = (mac ? [.local] : []) + latest
        // This Mac first, so Return alone opens it.
        if !near.isEmpty, latest.isEmpty || fold(L("Recent", "Gần đây"), "clock", "recent", near.count) { near.forEach(place) }
        let known = Set(places.map(\.id) + ["local"])
        let some = groups.filter { fits($0.name) }
        if !some.isEmpty {
            if fold(L("Groups", "Nhóm đã lưu"), "square.grid.2x2", "groups", some.count) { for g in some {
                let n = g.places.filter(known.contains).count
                row(.group(g, n), g.name, L(n == 1 ? "1 screen" : "\(n) screens", "\(n) màn"), "square.grid.2x2", tools: [("trash", L("Remove this group", "Xoá nhóm này"), { [weak self] in self?.onRemoveGroup(g) })])
            } }
        }
        let rest = found.filter { k in !latest.contains(k) }
        if !rest.isEmpty, fold(latest.isEmpty ? L("Servers", "Server") : L("Other servers", "Server khác"), "server.rack", "servers", rest.count) { rest.forEach(place) }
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
        go.title = n == 1 ? L("Open", "Mở") : L("Open \(n) side by side", "Mở \(n) màn cạnh nhau")
        go.setAccessibilityLabel(go.title); go.invalidateIntrinsicContentSize()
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
        case .group(let g, let n): if n > 0 { onGroup(g) } else { NSSound.beep() }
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
        func step(_ dx: Int, _ dy: Int) { if let i = TermTiling.next(from: at, dx: dx, dy: dy, in: all.map(\.frame)) { to(i) } else if dx != 0 { to(at + dx) } }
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
    /// Cmd-Return picks the lit line, for those who keep to the keyboard.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        if e.keyCode == 36, e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, field.currentEditor() != nil, rows.indices.contains(at), case .place(let k) = rows[at].goal { pick(k); return true }
        return super.performKeyEquivalent(with: e)
    }

    override func layout() {
        super.layout()
        let w = min(980, bounds.width - 40), x = ((bounds.width - w) / 2).rounded(), top: CGFloat = 20
        // Beside the field; where that would leave it too short, the library goes: it is a page of the panel anyway.
        let a = add.isHidden ? 0 : add.intrinsicContentSize.width + 8, l = more.intrinsicContentSize.width + 8
        let made = isDeck ? folder.intrinsicContentSize.width + 8 : 0
        let both = isDeck && w - a - made - l >= 180
        more.isHidden = !both
        box.frame = NSRect(x: x, y: top, width: w - a - made - (both ? l : 0), height: 36)
        more.frame = NSRect(x: box.frame.maxX + 8, y: top, width: l - 8, height: 36)
        folder.frame = NSRect(x: x + w - a - made + 8, y: top, width: max(0, made - 8), height: 36)
        add.frame = NSRect(x: x + w - a + 8, y: top, width: max(0, a - 8), height: 36)
        let low: CGFloat = 52
        scroll.frame = NSRect(x: x - 8, y: top + 46, width: w + 16, height: max(0, bounds.height - top - 46 - low))
        deck.frame = NSRect(x: x, y: top + 48, width: w, height: max(0, bounds.height - top - 48 - low))
        // Cards, as many beside each other as there is room for.
        let gap: CGFloat = 10, n = max(1, Int((w + gap) / (230 + gap))), each = ((w - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down)
        var y: CGFloat = 0, col = 0
        for l in lines {
            if let h = l.head {
                if col > 0 { y += TermStartRow.height + gap; col = 0 }
                if y > 0 { y += 6 }
                if h is TermFoldHead { h.frame = NSRect(x: 8, y: y, width: w, height: TermFoldHead.height); y += TermFoldHead.height + 4 } else { h.frame = NSRect(origin: NSPoint(x: 16, y: y + 8), size: h.fittingSize); y += 36 }
            }
            if let r = l.row {
                r.frame = NSRect(x: 8 + CGFloat(col) * (each + gap), y: y, width: each, height: TermStartRow.height)
                col += 1; if col == n { col = 0; y += TermStartRow.height + gap }
            }
        }
        if col > 0 { y += TermStartRow.height + gap }
        list.frame = NSRect(x: 0, y: 0, width: w + 16, height: y + 4)
        none.frame = NSRect(x: x + 8, y: top + 56, width: w, height: 18)
        hint.frame = NSRect(x: x + 8, y: bounds.height - 34, width: w, height: 18)
        foot.frame = NSRect(x: x, y: bounds.height - 44, width: w, height: 34)
        let g = go.intrinsicContentSize.width, c = clear.intrinsicContentSize.width
        go.frame = NSRect(x: w - g, y: 1, width: g, height: 32); clear.frame = NSRect(x: w - g - c - 8, y: 1, width: c, height: 32)
        count.frame = NSRect(x: 8, y: 8, width: max(0, w - g - c - 24), height: 18)
    }
}

/// A card of that page: what it is, and a word more under it. What else can be done with it is on buttons that come with the pointer.
final class TermStartRow: NSView {
    var goal: TermStart.Goal? { didSet { needsDisplay = true } }
    var onPress: (NSEvent.ModifierFlags) -> Void = { _ in }, onDrag: ((NSEvent) -> Void)?
    var lit = false { didSet { if lit != oldValue { needsDisplay = true; showTools() } } }
    var on = false { didSet { if on != oldValue { needsDisplay = true }; setAccessibilitySelected(on) } }
    private let look: FormLook, title: String, detail: String, icon: String
    private var tools: [FormButton] = []
    private var hovering = false { didSet { needsDisplay = true; showTools() } }

    init(_ title: String, detail: String, icon: String, tools: [(String, String, () -> Void)], _ look: FormLook) {
        self.title = title; self.detail = detail; self.icon = icon; self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        self.tools = tools.map { name, help, run in
            let b = FormButton("", .link, look, icon: name, run: run)
            b.toolTip = help; b.setAccessibilityLabel(help + ", " + title); b.isHidden = true
            addSubview(b)
            return b
        }
        toolTip = title
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel([title, detail].filter { !$0.isEmpty }.joined(separator: ", "))
        setAccessibilityCustomActions(tools.map { t in NSAccessibilityCustomAction(name: t.1) { t.2(); return true } })
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func accessibilityPerformPress() -> Bool { onPress([]); return true }
    override func mouseDown(with e: NSEvent) { if window?.isDrag(e) == true { onDrag?(e) } else { TermMotion.tap(self); onPress(e.modifierFlags) } }
    private func showTools() { for b in tools { b.isHidden = !(hovering || lit) } }
    override func layout() { super.layout(); for (i, b) in tools.enumerated() { b.frame = NSRect(x: bounds.width - 36 - CGFloat(i) * 30, y: 15, width: 28, height: 26) } }

    override func draw(_ dirtyRect: NSRect) {
        let r = min(look.small + 3, 11), p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        look.shade(on ? 0.14 : lit || hovering ? 0.09 : 0.045).setFill(); p.fill()
        (on ? look.accent : look.shade(lit ? 0.32 : 0.13)).setStroke(); p.lineWidth = on ? 2 : 1; p.stroke()
        let hue: FormLook.Hue = switch goal { case .place(let k): k == .local ? .plain : .server; case .group: .group; case .key: .key; case nil: .plain }
        let tile = NSRect(x: 11, y: 11, width: 34, height: 34)
        (on ? look.accent : look.tile(hue)).setFill(); NSBezierPath(roundedRect: tile, xRadius: min(look.small, 9), yRadius: min(look.small, 9)).fill()
        look.put(on ? "checkmark" : icon, 14, on ? look.onAccent : look.hue(hue), in: tile)
        func text(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight, _ c: NSColor) -> NSAttributedString {
            let st = NSMutableParagraphStyle(); st.lineBreakMode = .byTruncatingMiddle
            return NSAttributedString(string: s, attributes: [.font: look.font(size, weight), .foregroundColor: c, .paragraphStyle: st])
        }
        let room = max(0, bounds.width - 56 - (hovering || lit ? 10 + CGFloat(tools.count) * 30 : 12))
        let t = text(title, 13.5, .medium, look.ink), h = t.size().height
        t.draw(in: NSRect(x: 56, y: detail.isEmpty ? ((bounds.height - h) / 2).rounded() : 11, width: room, height: h))
        if !detail.isEmpty { text(detail, 12, .regular, look.quiet).draw(in: NSRect(x: 56, y: 30, width: room, height: 16)) }
    }
    static let height: CGFloat = 56
}
