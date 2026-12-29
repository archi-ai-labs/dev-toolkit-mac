import AppKit

// The panel at the right: the person's commands in their folders, those that were run, the library, and the settings. One button at the
// top right opens and shuts it, wherever the person is. It stands beside the page; where the window is too narrow for both it lies over it
// for as long as it is needed. When it is on which page is in TermAside.swift.

final class TermPanel: NSView, NSTextFieldDelegate {
    var onRun: (TermCommand) -> Void = { _ in }, onPaste: (TermCommand) -> Void = { _ in }
    /// Where there is no terminal. `ready`: it is not one of the person's own.
    var onKeep: (_ c: TermCommand, _ ready: Bool) -> Void = { _, _ in }
    var onAdd: () -> Void = {}, onShut: () -> Void = {}
    let deck: TermDeck, past: TermPast, library: TermDeck, settings: TermSettings
    /// It lies over the terminal and has a shadow; otherwise it stands beside it.
    var floats = false { didSet { layer?.shadowOpacity = floats ? (look.dark ? 0.5 : 0.22) : 0 } }
    var page: TermAside { way.page }
    private var way = TermAsideWay(home: TermAside.home())
    let look: FormLook
    private let filter = NSTextField(), box: FormBox, line = NSView()
    private var tabs: [(TermAside, FormButton)] = [], add: FormButton!, seek: FormButton!, sort: FormButton!, more: FormButton!, away: FormButton!, scope: TermSwitch!
    private var seeking = false
    /// There is a terminal for a command to be typed into.
    private var types = true
    /// Something is being added or changed: its form stands where the page was that it was opened from. The other pages can be looked at
    /// meanwhile; the form waits, with what was typed, and that page has a mark.
    private(set) var form: TermForm?
    private var make: ((FormLook) -> TermForm)?, under = TermAside.commands, ended: (Bool) -> Void = { _ in }
    private var back: FormButton!, head = NSTextField(labelWithString: ""), mark = NSView()
    /// It is what the panel shows.
    var isForm: Bool { form != nil && page == under && guest == nil }
    /// Something is asked or shown here for a moment, over the page and over a form, which wait.
    private(set) var guest: TermGuest?
    private var makeGuest: ((FormLook) -> TermGuest)?, left: (_ stays: Bool, _ held: Bool) -> Void = { _, _ in }
    /// It has more than a page of its own on it.
    var isTaken: Bool { isForm || guest != nil }

    init(_ look: FormLook, app: FormLook) {
        self.look = look
        box = FormBox(filter, look)
        deck = TermDeck(look, types: true, aside: true)
        library = TermDeck(look, types: true, library: true, aside: true)
        past = TermPast(look)
        settings = TermSettings(look, app: app)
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
            b.image = NSImage(systemSymbolName: p.icon, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
            b.font = look.font(13.5, .semibold)
            b.setAccessibilityRole(.radioButton); b.setAccessibilitySubrole(.init(rawValue: "AXTabButton"))
            b.layer?.cornerRadius = min(look.small, 8)
            if p == .settings { b.hint(p.name, .settings, look) }
            return (p, b)
        }
        add = FormButton(L("New command", "Lệnh mới"), .plain, look, icon: "plus") { [weak self] in self?.onAdd() }
        seek = tool("magnifyingglass", L("Search", "Tìm")) { [weak self] in self?.search(true) }
        away = tool("xmark", L("Stop searching", "Thôi tìm")) { [weak self] in self?.search(false) }
        sort = tool("arrow.up.arrow.down", L("Sort", "Sắp xếp")) { [weak self] in self?.openSort() }
        more = tool("ellipsis", L("More", "Thêm lựa chọn")) { [weak self] in self?.openMore() }
        back = tool("chevron.left", L("Back", "Quay lại")) { [weak self] in guard let self else { return }; if self.guest != nil { self.dismiss() } else { self.form?.back() } }
        back.hint(L("Back", "Quay lại"), keys: "esc", look)
        head.font = look.font(13.5, .semibold); head.textColor = look.ink; head.lineBreakMode = .byTruncatingTail
        mark.wantsLayer = true; mark.layer?.backgroundColor = look.accent.cgColor; mark.layer?.cornerRadius = 3
        scope = TermSwitch([L("This server", "Server này"), L("All", "Tất cả")], look) { [weak self] i in TermAside.everywhere = i == 1; self?.scope.pick(i); self?.past.everywhere = i == 1 }
        scope.pick(TermAside.everywhere ? 1 : 0)
        past.everywhere = TermAside.everywhere
        past.onAll = { [weak self] in TermAside.everywhere = true; self?.scope.pick(1); self?.past.everywhere = true }
        func acts(ready: Bool) -> TermCardActs {
            TermCardActs(run: { [weak self] in self?.onRun($0) }, paste: { [weak self] in self?.onPaste($0) }, keep: { [weak self] in self?.onKeep($0, ready) })
        }
        deck.acts = acts(ready: false); library.acts = acts(ready: true); past.acts = acts(ready: true)
        deck.onLibrary = { [weak self] in self?.showLibrary($0); self?.focus() }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(L("Commands, history, library and settings", "Lệnh, lịch sử, thư viện và cài đặt"))
        for v in tabs.map(\.1) + [line, add, scope, seek, sort, more, box, away, deck, past, library, settings, back, head, mark] as [NSView] { addSubview(v) }
        says()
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
        b.wantsLayer = true; b.hint(help, look); b.setAccessibilityLabel(help)
        return b
    }
    func show(_ kept: [TermCommand], folders: [String]) { deck.show(kept, folders: folders); library.show(kept, folders: []); past.saved = Set(kept.map(\.text)) }
    /// The screen in front: where the history is of. Nil: there is none, so it is of every place, and a click keeps a command instead.
    func show(place: String?, local: Bool, screens: Int = 0) {
        (form as? TermLogForm)?.draw()
        deck.screens = screens; library.screens = screens; past.screens = screens
        if types != (place != nil) { types = place != nil; says(); dress() }
        past.everywhere = place == nil || TermAside.everywhere
        guard let place else { return }
        past.place = place; scope.name(0, local ? L("This Mac", "Máy này") : L("This server", "Server này"))
    }
    private func says() {
        deck.types = types; library.types = types; past.types = types
    }

    // MARK: From page to page

    func turn(to p: TermAside) { dismiss(stays: true); var w = way; w.turn(to: p); go(w); if isForm { form?.focus() } }
    private func go(_ next: TermAsideWay, moves: Bool = true) {
        let old = way.page, was = tabs.map(\.1.frame), held = (window?.firstResponder as? NSView).flatMap { $0.isDescendant(of: self) ? $0 : nil }
        way = next
        guard next.page != old else { return }
        TermAside.keep(home: next.home)
        seeking = false
        filter.stringValue = ""; for p in [old, next.page] { find("", in: p) }
        dress(); layoutSubtreeIfNeeded()
        // What had the keyboard is gone, or it was the tab before.
        if let held, held.isHiddenOrHasHiddenAncestor || tabs.contains(where: { $0.1 === held }), let b = tabs.first(where: { $0.0 == next.page })?.1 { window?.makeFirstResponder(b) }
        guard moves else { return }
        for (t, f) in zip(tabs, was) { TermMotion.glide(t.1, from: f, scales: false) }
        let all = TermAside.allCases
        TermMotion.push(isForm ? form! : view(next.page), forward: all.firstIndex(of: next.page)! > all.firstIndex(of: old)!)
    }
    private func view(_ p: TermAside) -> NSView { switch p { case .commands: deck; case .history: past; case .library: library; case .settings: settings } }
    /// It comes up: at a form that waits, else at the commands or the history, never by itself at the library or the settings.
    func start() {
        var w = way
        if form != nil { w.turn(to: under) } else { w.start(); library.start() }
        go(w, moves: false)
    }

    // MARK: A form in place of a page

    /// `onEnd`: it is done with, and whether something was saved. The page is there again by then, as it was left.
    func open(_ make: @escaping (FormLook) -> TermForm, onEnd: @escaping (Bool) -> Void) {
        put(make, at: page, onEnd)
        dress(); layoutSubtreeIfNeeded()
    }
    private func put(_ make: @escaping (FormLook) -> TermForm, at p: TermAside, _ onEnd: @escaping (Bool) -> Void) {
        takeForm()
        let f = make(look)
        form = f; self.make = make; under = p; ended = onEnd
        f.onEnd = { [weak self] in self?.end($0) }
        addSubview(f, positioned: .below, relativeTo: back)
        f.stay.nextKeyView = back; back.nextKeyView = f.stops.first
    }
    /// The one that is open, gone without a word: what was in it is not wanted any more, or it is made anew.
    func takeForm() { form?.stop(); form?.removeFromSuperview(); form = nil; make = nil }
    private func end(_ saved: Bool) {
        let was = isForm, then = ended
        takeForm(); ended = { _ in }
        dress(); layoutSubtreeIfNeeded()
        if was { TermMotion.push(view(page), forward: false) }
        then(saved)
    }
    /// To the form that waits.
    func showForm() { if form != nil, !isForm { turn(to: under) } }
    func slideForm() { if let form { TermMotion.push(form, forward: true) } }

    // MARK: A question, or the keys

    /// Shows it; another one that is there goes, as if it had been left. `onLeft`: `stays` when the panel is wanted for something else at
    /// once, `held` when the keyboard was in it.
    func visit(_ make: @escaping (FormLook) -> TermGuest, onLeft: @escaping (_ stays: Bool, _ held: Bool) -> Void) {
        let moves = window != nil && !isHidden
        takeGuest()
        let g = make(look)
        guest = g; makeGuest = make; left = onLeft
        g.onEnd = { [weak self] then in self?.dismiss(); then?() }
        addSubview(g, positioned: .below, relativeTo: back)
        g.stops.last?.nextKeyView = back; back.nextKeyView = g.stops.first
        dress(); layoutSubtreeIfNeeded()
        if moves { TermMotion.push(g, forward: true) }
    }
    private func takeGuest() { guest?.removeFromSuperview(); guest = nil; makeGuest = nil }
    /// It goes and nothing is done; what was under it is there again.
    func dismiss(stays: Bool = false) {
        guard let g = guest else { return }
        let r = window?.firstResponder as? NSView, held = r === back || r?.isDescendant(of: g) == true, then = left
        takeGuest(); left = { _, _ in }
        if let form { form.stay.nextKeyView = back; back.nextKeyView = form.stops.first }
        dress(); layoutSubtreeIfNeeded()
        then(stays, held)
    }
    /// What it asks about is gone meanwhile.
    func checkGuest() { if let a = guest as? TermAsk, !a.question.stands() { dismiss() } }

    /// The settings' key. False: the panel is to be shut.
    func turnSettings(open: Bool) -> Bool {
        dismiss(stays: true)
        var w = way
        let stays = w.settings(open: open)
        go(w, moves: open)
        return stays
    }
    func showLibrary(_ words: String) {
        if let form, under == .library {   // the library is what was asked for, not the form in its place
            guard !form.changed else { showForm(); return form.ask { [weak self] in self?.end(false); self?.showLibrary(words) } }
            end(false)
        }
        turn(to: .library)
        filter.stringValue = words; find(words)
    }
    /// The panel before it, in other colours or words: at the same page and place.
    func follow(_ old: TermPanel) {
        way = old.way; seeking = old.seeking; types = old.types
        if let f = old.form, let make = old.make { put(make, at: old.under, old.ended); form?.follow(f); f.stop() }
        if let g = old.guest, let make = old.makeGuest { _ = g; visit(make, onLeft: old.left) }
        library.follow(old.library)
        says(); dress()
        if asks { filter.stringValue = old.filter.stringValue; find(filter.stringValue) }
        if old.bounds.width > 0 { frame = old.frame; layoutSubtreeIfNeeded(); settings.place = old.settings.place }
    }

    /// The field is there.
    private var asks: Bool { seeking || page == .library }
    private func dress() {
        for (p, b) in tabs {
            let on = p == page, waits = form != nil && p == under && !on
            b.isHidden = on && isTaken
            b.title = on ? p.name : ""
            b.layer?.backgroundColor = on ? look.shade(look.dark ? 0.14 : 0.09).cgColor : nil
            b.setAccessibilityLabel(waits ? p.name + ", " + L("not saved yet", "có nội dung chưa lưu") : p.name); b.setAccessibilityValue(on ? 1 : 0); b.needsDisplay = true
            view(p).isHidden = !on || isTaken
        }
        form?.isHidden = !isForm; back.isHidden = !isTaken; head.isHidden = !isTaken; head.stringValue = guest?.title ?? form?.title ?? ""
        mark.isHidden = form == nil || page == under
        superview?.needsLayout = true   // what is said at the foot has another place then
        defer { if isTaken { for v in [add, sort, more, scope, seek, box, away] as [NSView] { v.isHidden = true } } }
        add.isHidden = page != .commands; sort.isHidden = add.isHidden
        more.isHidden = page != .history || seeking; scope.isHidden = more.isHidden || !types
        seek.isHidden = asks || page == .settings; box.isHidden = !asks; away.isHidden = !seeking
        live()
        let find = page == .history ? L("Find in the history, e.g. docker", "Tìm trong lịch sử, VD: docker") : L("Find a command, e.g. docker", "Tìm lệnh, VD: docker")
        filter.placeholderAttributedString = NSAttributedString(string: find, attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(find)
        needsLayout = true
    }
    /// Shown or not: what is not seen is not kept up to date.
    private func live() { let on = !isHidden && !isTaken; deck.isLive = on && page == .commands; past.isLive = on && page == .history; library.isLive = on && page == .library }
    override func viewDidHide() { super.viewDidHide(); live() }
    override func viewDidUnhide() { super.viewDidUnhide(); live() }

    private func search(_ on: Bool) {
        seeking = on
        filter.stringValue = ""; find("")
        dress(); layoutSubtreeIfNeeded()
        if on { window?.makeFirstResponder(filter); box.focused = true } else if window?.firstResponder is NSText || window?.firstResponder === window { window?.makeFirstResponder(seek) }
    }
    private func find(_ s: String, in p: TermAside? = nil) { switch p ?? page { case .commands: deck.find(s); case .history: past.find(s); case .library: library.find(s); case .settings: break } }
    private func pressFirst() { switch page { case .commands: deck.pressFirst(); case .history: past.pressFirst(); case .library: library.pressFirst(); case .settings: break } }
    private func focusFirst() { switch page { case .commands: deck.focusFirst(); case .history: past.focusFirst(); case .library: library.focusFirst(); case .settings: settings.focusFirst() } }
    /// The keyboard comes here: to the field, or to the settings.
    func focus() {
        if let guest { return guest.focusFirst() }
        if isForm { form?.focus(); return }
        switch page {
        case .settings: settings.focusFirst()
        case .library: focusFinding()
        default: search(true)
        }
    }
    /// What had the keyboard is gone: the first of what is there has it.
    func regain() { if isTaken { focus() } else { focusFirst() } }
    /// The keyboard is in the search field; and back into it, with the words as they are.
    var isFinding: Bool { !box.isHidden && filter.currentEditor() != nil }
    func focusFinding() { window?.makeFirstResponder(filter); box.focused = true; filter.currentEditor()?.selectedRange = NSRange(location: filter.stringValue.utf16.count, length: 0) }
    func controlTextDidChange(_ n: Notification) { find(filter.stringValue) }
    func controlTextDidBeginEditing(_ n: Notification) { box.focused = true }
    func controlTextDidEndEditing(_ n: Notification) { box.focused = false }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        switch s {
        case #selector(NSResponder.cancelOperation(_:)): escape()
        case #selector(NSResponder.insertNewline(_:)): if !filter.stringValue.isEmpty { pressFirst() }
        case #selector(NSResponder.moveDown(_:)): focusFirst()
        default: return false
        }
        return true
    }
    /// One step back: the words, the subject, and then to the terminal.
    private func escape() {
        if asks, !filter.stringValue.isEmpty { filter.stringValue = ""; find(""); return }
        if page == .library, library.back() { return }
        if seeking { search(false) }
        onShut()
    }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { if guest != nil { dismiss() } else { escape() } } else { super.keyDown(with: e) } }

    private func openSort() {
        func item(_ t: String, _ icon: String, _ newest: Bool) -> TermChoiceItem {
            TermChoiceItem(title: t, icon: icon, on: TermAside.newestFirst == newest) { [weak self] in TermAside.newestFirst = newest; self?.deck.sorted() }
        }
        TermMenu.open([item(L("By name", "Theo tên"), "textformat", false), item(L("Latest saved first", "Mới lưu lên đầu"), "clock", true)], under: sort, look)
    }
    private func openMore() {
        let on = past.isOn
        var list = [TermChoiceItem(title: on ? L("Stop recording", "Ngừng ghi lịch sử") : L("Record again", "Ghi lại lịch sử"), icon: on ? "pause.circle" : "record.circle") { [weak self] in self?.past.onTurn(!on) }]
        if !past.isEmpty { list.append(TermChoiceItem(title: L("Clear all", "Xoá tất cả"), icon: "trash", apart: true) { [weak self] in self?.past.onClear() }) }
        TermMenu.open(list, under: more, look)
    }

    override func layout() {
        super.layout()
        let w = bounds.width, m: CGFloat = 12
        // The page that shows has its name beside its sign; the settings are at the other end.
        var x = m
        for (p, b) in tabs {
            let wide: CGFloat = p == page ? (b.intrinsicContentSize.width + 10).rounded(.up) : 36
            b.frame = NSRect(x: p == .settings ? w - m - wide : x, y: 9, width: wide, height: 30)
            x += wide + 4
        }
        if isTaken {   // the way back and what this is, and the other pages closer together at the end
            x = w - m + 4
            for (_, b) in tabs.reversed() where !b.isHidden { x -= 32; b.frame = NSRect(x: x, y: 9, width: 30, height: 30) }
            back.frame = NSRect(x: 8, y: 10, width: 28, height: 28)
            let h = head.intrinsicContentSize.height
            head.frame = NSRect(x: 38, y: 9 + ((30 - h) / 2).rounded(), width: max(0, x - 38 - 6), height: h)
            for v in [form, guest] as [NSView?] { v?.frame = NSRect(x: 0, y: 48, width: w, height: max(0, bounds.height - 48)) }
        }
        if let t = tabs.first(where: { $0.0 == under })?.1 { mark.frame = NSRect(x: t.frame.maxX - 9, y: t.frame.minY + 4, width: 6, height: 6) }
        line.frame = NSRect(x: 0, y: 47, width: w, height: 1)
        // At the commands the field comes under the button: how to add one is always there to see.
        let y: CGFloat = 58, under: CGFloat = seeking && page == .commands ? 40 : 0
        add.frame = NSRect(x: m, y: y, width: add.intrinsicContentSize.width + 10, height: 30)
        for b in [sort, more] as [FormButton] { b.frame = NSRect(x: w - m - 28, y: y + 1, width: 28, height: 28) }
        seek.frame = NSRect(x: w - m - 58, y: y + 1, width: 28, height: 28)
        scope.frame = NSRect(x: m, y: y, width: max(0, w - m * 2 - 66), height: 30)
        away.frame = NSRect(x: w - m - 28, y: y + under + 1, width: 28, height: 28)
        box.frame = NSRect(x: m, y: y + under - 1, width: w - m * 2 - (seeking ? 34 : 0), height: 32)
        let r = NSRect(x: 8, y: y + under + 40, width: w - 16, height: max(0, bounds.height - y - under - 40 - 6))
        for v in [deck, past, library] as [NSView] where v.frame != r { v.frame = r }
        settings.frame = NSRect(x: 8, y: 48, width: w - 16, height: max(0, bounds.height - 48 - 6))
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: layer!.cornerRadius, cornerHeight: layer!.cornerRadius, transform: nil)
    }
}

/// The commands that were run, by day. A click opens one, to run or type it again; it can be copied, or saved with a name and a group.
final class TermPast: NSView {
    var acts = TermCardActs()
    var onSave: (TermRan) -> Void = { _ in }, onRemove: (TermRan) -> Void = { _ in }
    var onTurn: (Bool) -> Void = { _ in }, onClear: () -> Void = {}, onAll: () -> Void = {}
    /// Where it comes from, asked when it is drawn.
    var source: () -> [TermRan] = { [] }
    var isOn = true { didSet { if isOn != oldValue { changed() } } }
    /// There is a terminal to type into.
    var types = true { didSet { if types != oldValue { changed() } } }
    /// So many screens get a command that is run or pasted.
    var screens = 0 { didSet { if screens != oldValue { changed() } } }
    /// The card that shows all of its command.
    private var opened: NSUserInterfaceItemIdentifier?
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
    func pressFirst() {
        guard let c = rows.first(where: { $0 is TermCard }) as? TermCard else { return }
        if !c.isOpen { turn(c) }
        c.focusSafe()
    }
    private func turn(_ c: TermCard) { TermCard.turn(c, in: list, &opened) { needsLayout = true; layoutSubtreeIfNeeded() } }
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
        var f = acts.face(TermCommand(text: r.text), name: r.text, mine: false, types: types, screens: screens)
        f.mark = kept ? "star.fill" : nil; f.under = under
        if !kept { f.quick = TermDeed(name: TermKeys.name(.save), icon: "star") { [weak self] in self?.onSave(r) } }
        f.menu = [f.quick].compactMap { $0 }
            + [.copy(r.text), TermDeed(name: L("Remove from the history", "Xoá khỏi lịch sử"), icon: "trash", apart: true) { [weak self] in self?.onRemove(r) }]
        let c = TermCard(f, look)
        c.identifier = .init("ran " + r.place + " " + r.text)
        c.isOpen = c.identifier == opened
        c.onTurn = { [weak self, weak c] in if let c { self?.turn(c) } }
        return c
    }
    override func layout() {
        super.layout()
        scroll.frame = bounds
        let w = bounds.width
        var y: CGFloat = 0
        for v in rows {
            if let c = v as? TermCard { let h = c.height(in: w, flat: TermCard.height); v.frame = NSRect(x: 0, y: y, width: w, height: h); y += h + 2 }
            else if v is FormButton { v.frame = NSRect(x: 0, y: y + 4, width: w, height: 30); y += 40 }
            else { v.frame = NSRect(x: 9, y: y + (y == 0 ? 2 : 12), width: w - 18, height: 17); y = v.frame.maxY + 5 }
        }
        list.frame = NSRect(x: 0, y: 0, width: w, height: y + 8)
        let h = none.isHidden ? 0 : none.sizeThatFits(NSSize(width: w - 20, height: 400)).height
        none.frame = NSRect(x: 10, y: 8, width: w - 20, height: h)
        act.frame = NSRect(x: 10, y: 18 + h, width: act.intrinsicContentSize.width, height: 30)
    }
}
