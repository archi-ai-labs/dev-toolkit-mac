import AppKit

// The panel at the right of the screens: the commands in their folders, and those that were run. One button at the top right opens and
// shuts it. It stands beside the terminal; where the window is too narrow for both it lies over it for as long as it is needed.

/// A page of the panel.
enum TermAside: String, CaseIterable {
    case commands, history
    var name: String { self == .commands ? L("Commands", "Lệnh") : L("History", "Lịch sử") }
    var icon: String { self == .commands ? "curlybraces" : "clock.arrow.circlepath" }

    private static let key = "terminalPanelPage", openKey = "terminalPanel", sortKey = "terminalCommandsNewest", allKey = "terminalHistoryAll"
    static var saved: TermAside {
        get { UserDefaults.standard.string(forKey: key).flatMap(TermAside.init) ?? .commands }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
    /// As the person left it. Nil until they press the button: then it is open on a server and shut on this Mac.
    static var isOpen: Bool? { get { UserDefaults.standard.object(forKey: openKey) as? Bool } set { UserDefaults.standard.set(newValue, forKey: openKey) } }
    /// The commands: the latest saved first, or by name.
    static var newestFirst: Bool { get { UserDefaults.standard.bool(forKey: sortKey) } set { UserDefaults.standard.set(newValue, forKey: sortKey) } }
    /// The history: of every server, or of the one in front.
    static var everywhere: Bool { get { UserDefaults.standard.bool(forKey: allKey) } set { UserDefaults.standard.set(newValue, forKey: allKey) } }
}

final class TermPanel: NSView, NSTextFieldDelegate {
    static let width: CGFloat = 288
    var onCommand: (TermCommand) -> Void = { _ in }, onAdd: () -> Void = {}, onShut: () -> Void = {}
    let deck: TermDeck, past: TermPast
    /// It lies over the terminal and has a shadow; otherwise it stands beside it.
    var floats = false { didSet { layer?.shadowOpacity = floats ? (look.dark ? 0.5 : 0.22) : 0 } }
    private(set) var page = TermAside.saved
    private let look: FormLook, filter = NSTextField(), box: FormBox, line = NSView()
    private var tabs: [(TermAside, FormButton)] = [], add: FormButton!, seek: FormButton!, sort: FormButton!, more: FormButton!, away: FormButton!, scope: TermSwitch!
    private var seeking = false

    init(_ look: FormLook) {
        self.look = look
        box = FormBox(filter, look)
        let types = L("Types it; you press Return", "Gõ sẵn, bạn nhấn Return")
        deck = TermDeck(look, says: (types, types), aside: true)
        past = TermPast(look)
        super.init(frame: .zero)
        isHidden = true   // until the window opens it
        look.frame(self)
        layer?.masksToBounds = false
        shadow = NSShadow()
        layer?.shadowColor = NSColor.black.cgColor; layer?.shadowOpacity = 0; layer?.shadowRadius = 22; layer?.shadowOffset = CGSize(width: -4, height: 0)
        line.wantsLayer = true; line.layer?.backgroundColor = look.shade(0.12).cgColor
        filter.isBordered = false; filter.drawsBackground = false; filter.focusRingType = .none
        filter.font = look.font(13); filter.textColor = look.ink
        filter.cell?.isScrollable = true; filter.cell?.wraps = false; filter.cell?.usesSingleLineMode = true
        filter.delegate = self
        tabs = TermAside.allCases.map { p in
            let b = tool(p.icon, p.name) { [weak self] in self?.turn(to: p) }
            b.setAccessibilityRole(.radioButton); b.setAccessibilitySubrole(.init(rawValue: "AXTabButton"))
            b.layer?.cornerRadius = min(look.small, 8)
            return (p, b)
        }
        add = FormButton(L("New command", "Lệnh mới"), .plain, look, icon: "plus") { [weak self] in self?.onAdd() }
        seek = tool("magnifyingglass", L("Search", "Tìm")) { [weak self] in self?.search(true) }
        away = tool("xmark", L("Stop searching", "Thôi tìm")) { [weak self] in self?.search(false) }
        sort = tool("arrow.up.arrow.down", L("Sort", "Sắp xếp")) { [weak self] in self?.openSort() }
        more = tool("ellipsis", L("More", "Thêm lựa chọn")) { [weak self] in self?.openMore() }
        scope = TermSwitch([L("This server", "Server này"), L("All", "Tất cả")], look) { [weak self] i in TermAside.everywhere = i == 1; self?.scope.pick(i); self?.past.everywhere = i == 1 }
        scope.pick(TermAside.everywhere ? 1 : 0)
        past.everywhere = TermAside.everywhere
        past.onAll = { [weak self] in TermAside.everywhere = true; self?.scope.pick(1); self?.past.everywhere = true }
        deck.onCommand = { [weak self] in self?.onCommand($0) }
        deck.onRecipe = { [weak self] in self?.onCommand($0.command) }
        past.onCommand = { [weak self] in self?.onCommand(TermCommand(text: $0.text)) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(L("Commands and history", "Lệnh và lịch sử"))
        for v in tabs.map(\.1) + [line, add, scope, seek, sort, more, box, away, deck, past] as [NSView] { addSubview(v) }
        dress()
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {}   // not through to the terminal under it

    private func tool(_ icon: String, _ help: String, _ run: @escaping () -> Void) -> FormButton {
        weak var me: NSView?
        let b = FormButton("", .link, look, icon: icon) { if let me { TermMotion.tap(me) }; run() }
        me = b
        b.wantsLayer = true; b.toolTip = help; b.setAccessibilityLabel(help)
        return b
    }
    func show(_ kept: [TermCommand]) { deck.show(kept); past.saved = Set(kept.map(\.text)) }
    /// The screen in front: where the history is of.
    func show(place: String, local: Bool) { past.place = place; scope.name(0, local ? L("This Mac", "Máy này") : L("This server", "Server này")) }

    private func turn(to p: TermAside) {
        guard p != page else { return }
        let forward = p == .history
        page = p; TermAside.saved = p
        if seeking { search(false) }
        dress(); layoutSubtreeIfNeeded()
        TermMotion.push(p == .commands ? deck : past, forward: forward)
    }
    private func dress() {
        for (p, b) in tabs {
            b.layer?.backgroundColor = p == page ? look.shade(look.dark ? 0.14 : 0.09).cgColor : nil
            b.setAccessibilityValue(p == page ? 1 : 0)
        }
        let mine = page == .commands
        add.isHidden = !mine || seeking; sort.isHidden = !mine || seeking
        scope.isHidden = mine || seeking; more.isHidden = mine || seeking
        seek.isHidden = seeking; box.isHidden = !seeking; away.isHidden = !seeking
        deck.isHidden = !mine; past.isHidden = mine; live()
        let find = mine ? L("Find a command, e.g. docker", "Tìm lệnh, VD: docker") : L("Find in the history, e.g. docker", "Tìm trong lịch sử, VD: docker")
        filter.placeholderAttributedString = NSAttributedString(string: find, attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(find)
        needsLayout = true
    }
    /// Shown or not: what is not seen is not kept up to date.
    private func live() { let on = !isHidden; deck.isLive = on && page == .commands; past.isLive = on && page == .history }
    override func viewDidHide() { super.viewDidHide(); live() }
    override func viewDidUnhide() { super.viewDidUnhide(); live() }

    private func search(_ on: Bool) {
        seeking = on
        filter.stringValue = ""; find("")
        dress(); layoutSubtreeIfNeeded()
        if on { window?.makeFirstResponder(filter); box.focused = true } else if window?.firstResponder is NSText || window?.firstResponder === window { window?.makeFirstResponder(seek) }
    }
    private func find(_ s: String) { if page == .commands { deck.find(s) } else { past.find(s) } }
    func focus() { search(true) }
    func controlTextDidChange(_ n: Notification) { find(filter.stringValue) }
    func controlTextDidEndEditing(_ n: Notification) { box.focused = false }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.cancelOperation(_:)): escape()
        case #selector(NSResponder.insertNewline(_:)): if !filter.stringValue.isEmpty { page == .commands ? deck.pressFirst() : past.pressFirst() }
        case #selector(NSResponder.moveDown(_:)): page == .commands ? deck.focusFirst() : past.focusFirst()
        default: return false
        }
        return true
    }
    /// One step back: the words, and then to the terminal.
    private func escape() {
        if !filter.stringValue.isEmpty { filter.stringValue = ""; find("") } else { if seeking { search(false) }; onShut() }
    }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { escape() } else { super.keyDown(with: e) } }

    private func openSort() {
        func item(_ t: String, _ icon: String, _ newest: Bool) -> TermChoiceItem {
            TermChoiceItem(title: t, icon: icon, on: TermAside.newestFirst == newest) { [weak self] in TermAside.newestFirst = newest; self?.deck.sorted() }
        }
        TermMenu.open([item(L("By name", "Theo tên"), "textformat", false), item(L("Latest saved first", "Mới lưu lên đầu"), "clock", true)], under: sort, look)
    }
    private func openMore() {
        let on = past.isOn
        var list = [TermChoiceItem(title: on ? L("Stop recording", "Ngừng ghi lịch sử") : L("Record again", "Ghi lại lịch sử"), icon: on ? "pause.circle" : "record.circle") { [weak self] in self?.past.onTurn(!on) }]
        if !past.isEmpty { list.append(TermChoiceItem(title: L("Clear all…", "Xoá tất cả…"), icon: "trash", apart: true) { [weak self] in self?.past.onClear() }) }
        TermMenu.open(list, under: more, look)
    }

    override func layout() {
        super.layout()
        let w = bounds.width, m: CGFloat = 12
        for (i, t) in tabs.enumerated() { t.1.frame = NSRect(x: m + CGFloat(i) * 40, y: 9, width: 36, height: 30) }
        line.frame = NSRect(x: 0, y: 47, width: w, height: 1)
        let y: CGFloat = 58
        add.frame = NSRect(x: m, y: y, width: add.intrinsicContentSize.width, height: 30)
        for b in [sort, more] as [FormButton] { b.frame = NSRect(x: w - m - 28, y: y + 1, width: 28, height: 28) }
        seek.frame = NSRect(x: w - m - 58, y: y + 1, width: 28, height: 28)
        scope.frame = NSRect(x: m, y: y, width: max(0, w - m * 2 - 66), height: 30)
        away.frame = NSRect(x: w - m - 28, y: y + 1, width: 28, height: 28)
        box.frame = NSRect(x: m, y: y - 1, width: w - m * 2 - 34, height: 32)
        let r = NSRect(x: 8, y: y + 40, width: w - 16, height: max(0, bounds.height - y - 40 - 6))
        for v in [deck, past] as [NSView] where v.frame != r { v.frame = r }
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: layer!.cornerRadius, cornerHeight: layer!.cornerRadius, transform: nil)
    }
}

/// The commands that were run, by day. A click types one again; it can be copied, or saved with a name and a folder.
final class TermPast: NSView {
    var onCommand: (TermRan) -> Void = { _ in }, onSave: (TermRan) -> Void = { _ in }, onRemove: (TermRan) -> Void = { _ in }
    var onTurn: (Bool) -> Void = { _ in }, onClear: () -> Void = {}, onAll: () -> Void = {}
    /// Where it comes from, asked when it is drawn.
    var source: () -> [TermRan] = { [] }
    var isOn = true { didSet { if isOn != oldValue { changed() } } }
    var place = "" { didSet { if place != oldValue, !everywhere { changed() } } }
    var everywhere = false { didSet { if everywhere != oldValue { most = Self.step; changed() } } }
    var saved: Set<String> = [] { didSet { if saved != oldValue { changed() } } }
    /// It can be seen.
    var isLive = false { didSet { if isLive, !oldValue, stale { fill() } } }
    var isEmpty: Bool { source().isEmpty }
    private let look: FormLook, scroll = NSScrollView(), list = TermList(), none = NSTextField(wrappingLabelWithString: "")
    private var words = "", stale = true, most = TermPast.step, rows: [NSView] = [], act: FormButton!
    /// So many are drawn at a time.
    private static let step = 50

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = list
        none.font = look.font(12.5); none.textColor = look.quiet; none.isSelectable = false
        act = FormButton("", .plain, look) { [weak self] in guard let self else { return }; if self.isOn { self.onAll() } else { self.onTurn(true) } }
        for v in [scroll, none, act] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func changed() { if isLive { fill() } else { stale = true } }
    func find(_ s: String) { let w = s.trimmingCharacters(in: .whitespaces); if w != words { words = w; most = Self.step; changed(); scroll.contentView.scroll(to: .zero) } }
    func pressFirst() { (rows.first { $0 is TermCard } as? TermCard)?.performClick(nil) }
    func focusFirst() { if let c = rows.first(where: { $0 is TermCard }) { window?.makeFirstResponder(c) } }

    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    private static func name(_ day: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(day) { return L("Today", "Hôm nay") }
        if c.isDateInYesterday(day) { return L("Yesterday", "Hôm qua") }
        let f = DateFormatter(); f.locale = Locale(identifier: L("en", "vi")); f.setLocalizedDateFormatFromTemplate("EEEEdM")
        let s = f.string(from: day)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
    private func fill() {
        stale = false
        let held = (window?.firstResponder as? TermCard).flatMap { $0.superview === list ? $0.identifier : nil }
        rows.forEach { $0.removeFromSuperview() }; rows = []
        let all = source(), days = TermRecall.days(all, place: everywhere ? nil : place, words: words)
        var left = most, more = false
        if !isOn, !days.isEmpty {   // said above the old ones too
            let t = NSTextField(labelWithString: L("Recording is off.", "Đang tắt ghi lịch sử.")); t.font = look.font(12.5); t.textColor = look.ink
            rows.append(t)
        }
        for d in days {
            if left == 0 { more = true; break }
            let h = NSTextField(labelWithString: Self.name(d.day)); h.font = look.font(12, .semibold); h.textColor = look.quiet; h.setAccessibilityRole(.staticText)
            rows.append(h)
            for r in d.ran.prefix(left) { rows.append(card(r)) }
            if d.ran.count > left { more = true }
            left -= min(left, d.ran.count)
        }
        if more { rows.append(FormButton(L("Show more", "Xem thêm"), .link, look, icon: "chevron.down") { [weak self] in self?.most += Self.step; self?.fill() }) }
        rows.forEach(list.addSubview)
        none.isHidden = !days.isEmpty; act.isHidden = true
        if days.isEmpty {
            let elsewhere = !everywhere && !all.isEmpty
            if !words.isEmpty { none.stringValue = L("No command like that.", "Không có lệnh nào như vậy.") }
            else if !isOn, all.isEmpty || elsewhere { none.stringValue = L("Recording is off.", "Đang tắt ghi lịch sử."); act.isHidden = false; act.title = L("Record again", "Ghi lại lịch sử") }
            else if elsewhere { none.stringValue = L("Nothing was run here yet.", "Chưa chạy lệnh nào ở đây."); act.isHidden = false; act.title = L("Show all", "Xem tất cả") }
            else { none.stringValue = L("Commands you run will be listed here, on this Mac only. Those that look like they have a password or a key in them are left out.", "Lệnh bạn chạy sẽ hiện ở đây, chỉ lưu trên máy này. Lệnh có vẻ chứa mật khẩu hay khoá thì bỏ qua.") }
            act.setAccessibilityLabel(act.title); act.invalidateIntrinsicContentSize()
        }
        needsLayout = true; layoutSubtreeIfNeeded()
        if let held, let v = rows.first(where: { $0.identifier == held }) { window?.makeFirstResponder(v) }
    }
    private func card(_ r: TermRan) -> TermCard {
        let kept = saved.contains(r.text), at = Self.clock.string(from: r.at), name = r.place == "local" ? L("This Mac", "Máy này") : r.name
        let under = ((everywhere ? [name] : []) + [at] + (r.times > 1 ? [L("\(r.times) times", "\(r.times) lần")] : [])).joined(separator: " · ")
        var tools: [(icon: String, name: String, run: () -> Void)] = [("trash", L("Remove", "Xoá"), { [weak self] in self?.onRemove(r) })]
        if !kept { tools.append(("star", L("Save as a command…", "Lưu thành lệnh…"), { [weak self] in self?.onSave(r) })) }
        tools.append(("doc.on.doc", L("Copy", "Chép"), { let p = NSPasteboard.general; p.clearContents(); p.setString(r.text, forType: .string) }))
        let c = TermCard(r.text, code: r.text, asks: "", mark: kept ? "star.fill" : nil, says: L("Types it; you press Return", "Gõ sẵn, bạn nhấn Return") + (kept ? ". " + L("Saved in Commands", "Đã lưu trong Lệnh") : ""), under: under, tools: tools, look) { [weak self] in self?.onCommand(r) }
        c.identifier = .init("ran " + r.place + " " + r.text)
        return c
    }
    override func layout() {
        super.layout()
        scroll.frame = bounds
        let w = bounds.width
        var y: CGFloat = 0
        for v in rows {
            if v is TermCard { v.frame = NSRect(x: 0, y: y, width: w, height: TermCard.height); y += TermCard.height + 2 }
            else if v is FormButton { v.frame = NSRect(x: 0, y: y + 4, width: w, height: 30); y += 40 }
            else { v.frame = NSRect(x: 9, y: y + (y == 0 ? 2 : 12), width: w - 18, height: 17); y = v.frame.maxY + 5 }
        }
        list.frame = NSRect(x: 0, y: 0, width: w, height: y + 8)
        let h = none.isHidden ? 0 : none.sizeThatFits(NSSize(width: w - 20, height: 400)).height
        none.frame = NSRect(x: 10, y: 8, width: w - 20, height: h)
        act.frame = NSRect(x: 10, y: 18 + h, width: act.intrinsicContentSize.width, height: 30)
    }
}
