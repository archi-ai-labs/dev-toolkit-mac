import AppKit

// The forms on the panel: a command, a server, a group of servers (TermGroupForm.swift). TermPanel shows one in place of a page, and
// TermWindow opens it and puts what it makes in the file.

/// What they share: the fields, one under the other and scrolling where there is no room, and under them, always in sight, Save.
class TermForm: NSView, NSTextFieldDelegate {
    let look: FormLook, title: String
    /// It is done with. True: something was saved.
    var onEnd: (Bool) -> Void = { _ in }
    private let scroll = NSScrollView(), page = TermList(), foot = TermList(), line = NSView(), said = NSTextField(wrappingLabelWithString: "")
    private var parts: [TermPart] = [], first: [String] = []
    private(set) var stops: [NSView] = []
    private(set) var fields: [TermField] = [], save: FormButton!, stay: FormButton!, drop: FormButton!
    /// Save was pressed: what is still missing is said from then on.
    private(set) var pressed = false
    /// What to do once the person let go of what they typed. Set: they are being asked.
    private var after: (() -> Void)?
    private weak var held: NSView?
    var isAsking: Bool { after != nil }

    /// `action`: what its button does.
    init(_ look: FormLook, _ title: String, action: String = L("Save", "Lưu")) {
        self.look = look; self.title = title
        super.init(frame: .zero)
        wantsLayer = true
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        scroll.documentView = page
        line.wantsLayer = true; line.layer?.backgroundColor = look.shade(0.12).cgColor
        said.isSelectable = false
        save = FormButton(action, .primary, look) { [weak self] in self?.go() }
        stay = FormButton(L("Go on writing", "Viết tiếp"), .primary, look) { [weak self] in self?.answer(drop: false) }
        drop = FormButton(L("Discard", "Bỏ đi"), .plain, look) { [weak self] in self?.answer(drop: true) }
        for v in [said, save, stay, drop] as [NSView] { foot.addSubview(v) }
        for v in [scroll, foot, line] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    // MARK: Parts

    func field(_ name: String, _ text: String, example: String, code: Bool = false, needed: Bool = false, secret: Bool = false) -> TermField {
        let f = TermField(look, name, text, example: example, code: code, needed: needed, secret: secret)
        f.input.delegate = self
        f.onFocus = { [weak self, weak f] on in if let self, let f { if on { let row = f.superview ?? f; row.scrollToVisible(row.bounds) }; self.focused(f, on) } }
        fields.append(f)
        return f
    }
    /// Puts the form together, once. `stops`: where Tab goes, in order; Save comes after them.
    func lay(_ parts: [TermPart], stops: [NSView]) {
        self.parts = parts; self.stops = stops
        parts.forEach(page.addSubview)
        let all: [NSView] = stops + [save, drop, stay]
        for (a, b) in zip(all, all.dropFirst() + [all[0]]) { a.nextKeyView = b }
        draw()
        first = stamp
    }
    /// Everything that can be changed here, as words.
    var stamp: [String] { fields.map(\.input.stringValue) }
    var changed: Bool { stamp != first }
    /// The same form in other colours or words: what was typed, and where.
    func follow(_ old: TermForm) {
        for (a, b) in zip(fields, old.fields) { a.input.stringValue = b.input.stringValue; a.show() }
        pressed = old.pressed
        draw()
        first = old.first
        if let i = old.fields.firstIndex(where: \.input.isActive) { held = fields[i].input }
        if let a = old.after { ask(a) }
    }

    /// Looks at what is in it, and says what is wrong where it is.
    func draw() {}
    /// Saves. Answers with what went wrong, or nil. Called when nothing is missing any more.
    func keep() -> String? { nil }
    /// Where something is still wrong.
    func wrong() -> NSView? { nil }
    /// The keyboard came to this field, or went.
    func focused(_ f: TermField, _ on: Bool) {}
    /// It is put away.
    func stop() {}

    func say(_ words: String?) {
        said.stringValue = words ?? ""; said.font = look.font(12.5); said.textColor = isAsking ? look.ink : look.warn
        needsLayout = true
    }

    // MARK: Save, back

    func go() {
        guard !isAsking else { return }
        pressed = true; say(nil); draw()
        if let v = wrong() { if let f = v as? TermField { f.focus() } else { window?.makeFirstResponder(v) }; return }
        if let wrong = keep() { return say(wrong) }
        onEnd(true)
    }
    /// Back. What was typed goes only when the person says so.
    func back() { if isAsking { answer(drop: false) } else if changed { ask { [weak self] in self?.onEnd(false) } } else { onEnd(false) } }
    func ask(_ then: @escaping () -> Void) {
        if after == nil { held = (window?.firstResponder as? NSTextView).flatMap { $0.delegate as? NSView } ?? held }
        after = then
        say(L("Discard what you typed?", "Bỏ những gì vừa nhập?"))
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(stay)
        NSAccessibility.post(element: window ?? self, notification: .announcementRequested, userInfo: [.announcement: said.stringValue, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    private func answer(drop: Bool) {
        let then = after
        after = nil; say(nil)
        if drop { then?() } else { focus() }
    }

    // MARK: The keyboard

    /// Where the person begins: the first field that must be filled and is not.
    func focusFirst() {
        layoutSubtreeIfNeeded()
        begin().focus()
        fields.forEach { $0.moves = true }
    }
    func begin() -> TermField { fields.first { $0.input.isAccessibilityRequired() && $0.input.isBlank } ?? fields[0] }
    /// The keyboard is back, at the field it was in.
    func focus() {
        if isAsking { window?.makeFirstResponder(stay) } else if let f = held?.superview as? TermField, f.isDescendant(of: self) { f.focus() } else { begin().focus() }
        fields.forEach { $0.moves = true }
    }
    var hasKeyboard: Bool {
        let r = window?.firstResponder as? NSView
        return ((r as? NSTextView)?.delegate as? NSView ?? r)?.isDescendant(of: self) == true
    }
    /// It is out of sight for now.
    override func viewDidHide() {
        super.viewDidHide()
        if let i = fields.first(where: \.input.isActive)?.input { held = i }
    }
    func controlTextDidChange(_ n: Notification) { fields.first { $0.input === n.object as? NSTextField }?.show(); say(nil); draw() }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { go(); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { back(); return true }
        return false
    }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { back() } else { super.keyDown(with: e) } }
    override func mouseDown(with event: NSEvent) {}   // not through to what is under it

    // MARK: Where things go

    static let rim: CGFloat = 16
    override func layout() {
        super.layout()
        let w = bounds.width, inner = max(0, w - Self.rim * 2)
        var y: CGFloat = 0
        said.isHidden = said.stringValue.isEmpty
        if !said.isHidden {
            let h = said.sizeThatFits(NSSize(width: inner + 4, height: 200)).height
            said.frame = NSRect(x: Self.rim - 2, y: 2, width: inner + 4, height: h); y = h + 12
        }
        save.isHidden = isAsking; stay.isHidden = !isAsking; drop.isHidden = !isAsking
        save.frame = NSRect(x: Self.rim, y: y, width: inner, height: 34)
        drop.frame = NSRect(x: Self.rim, y: y, width: (inner - 8) / 2, height: 34); stay.frame = drop.frame.offsetBy(dx: drop.frame.width + 8, dy: 0)
        let low = y + 34 + Self.rim, room = max(0, bounds.height - low - 10)
        // A list takes what is left over and scrolls in it; where that is too little it is whole, and the page scrolls.
        let list = parts.lazy.compactMap { $0 as? TermTickList }.first
        list?.room = nil
        var heights = parts.map { $0.isHidden ? 0 : $0.lay(inner) }
        if let list, let i = parts.firstIndex(where: { $0 === list }) {
            let rest = room - 14 - (heights.reduce(0, +) - heights[i])
            if heights[i] > rest, rest >= TermTickList.least { list.room = rest; heights[i] = list.lay(inner) }
        }
        var at: CGFloat = 14
        for (p, h) in zip(parts, heights) where !p.isHidden { p.frame = NSRect(x: Self.rim, y: at, width: inner, height: h); at += h }
        page.frame = NSRect(x: 0, y: 0, width: w, height: at)
        let had = scroll.frame.height
        scroll.frame = NSRect(x: 0, y: 0, width: w, height: min(at, room))
        // The window got lower: the field in hand stays in sight.
        if scroll.frame.height < had, let f = fields.first(where: \.input.isActive), let row = f.superview { row.scrollToVisible(row.bounds) }
        line.isHidden = at <= room + 0.5 && list?.room == nil
        line.frame = NSRect(x: 0, y: scroll.frame.maxY, width: w, height: 1)
        foot.frame = NSRect(x: 0, y: scroll.frame.maxY + (line.isHidden ? 0 : 10), width: w, height: low)
    }
}

/// A command to keep.
final class TermCommandForm: TermForm {
    private let command: TermCommand, all: [TermCommand], closed: [String], groups: [String], put: (TermCommand) -> String?, naming: Bool
    private var text: TermField!, called: TermNameRow!, group: TermField!, list: TermSuggest
    private var over: TermFieldRow!, under: TermFieldRow!
    /// The group was typed in since the keyboard came to it: then the list is searched, and before that it is whole.
    private var typed = false
    private var looked: (text: String, secret: Bool) = ("", false)

    /// `all`: every command kept, to name this one like them. `closed`: the servers' addresses, never told to a model.
    /// `naming`: the form was opened for the name.
    init(_ look: FormLook, _ old: TermCommand, new: Bool, groups: [String], all: [TermCommand] = [], closed: [String] = [], naming: Bool = false, keep: @escaping (TermCommand) -> String?) {
        command = old; put = keep; self.groups = groups; self.all = all.filter { $0.id != old.id }; self.closed = closed
        self.naming = naming || new && !old.text.isEmpty   // the command is there: what is left is its name
        list = TermSuggest(look)
        super.init(look, new ? L("New command", "Lệnh mới") : L("Edit command", "Sửa lệnh"))
        text = field(L("Command", "Lệnh"), old.text, example: L("e.g. docker ps", "VD: docker ps"), code: true, needed: true)
        called = TermNameRow(look, field(L("Name", "Tên"), old.name, example: L("e.g. Running containers", "VD: Container đang chạy")))
        called.onPick = { [weak self] in self?.draw() }
        group = field(L("Group", "Nhóm"), old.group, example: L("Pick one or type a new one", "Chọn hoặc gõ tên mới"))
        over = TermFieldRow(look, text); under = TermFieldRow(look, group)
        // The name comes last: it is made of the other two, and the names on offer have their room at the end.
        lay([over, under, called], stops: [text.input, group.input, called.field.input] + called.lines)
    }
    required init?(coder: NSCoder) { nil }
    override func begin() -> TermField { naming ? called.field : super.begin() }

    // MARK: The groups, under their field

    override func focused(_ f: TermField, _ on: Bool) {
        if f === text, !on { draw() }   // the command is written: a model may be asked now
        guard f === group else { return }
        if on { typed = false; suggest() } else { list.shut() }
    }
    private func suggest() {
        guard let window, window.isVisible, !isHiddenOrHasHiddenAncestor else { return }
        let now = group.input.stringValue
        let items = TermFolder.offers(typed ? now : "", groups, command: text.input.stringValue).map { o in
            switch o {
            case .pick(let g, let hint):
                TermChoiceItem(title: g, detail: hint ? L("Suggested", "Gợi ý") : "", icon: "folder", on: TermFolder.same(g, now)) { [weak self] in self?.take(g) }
            case .make(let g):
                TermChoiceItem(title: L("Make the group “\(g)”", "Tạo nhóm “\(g)”"), icon: "folder.badge.plus", apart: true) { [weak self] in self?.take(g) }
            }
        }
        list.show(items, under: group, lit: typed && !TermFolder.tidied(now).isEmpty)
    }
    private func take(_ g: String) { group.input.stringValue = g; group.input.caretToEnd(); group.show(); typed = false; draw() }
    override func controlTextDidChange(_ n: Notification) {
        super.controlTextDidChange(n)
        if n.object as? NSTextField === group.input { typed = true; suggest() }
    }
    override func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        guard c === group.input else { return super.control(c, textView: textView, doCommandBy: s) }
        switch s {
        case #selector(NSResponder.moveDown(_:)): if list.isOpen { list.step(1) } else { typed = false; suggest() }
        case #selector(NSResponder.moveUp(_:)) where list.isOpen: list.step(-1)
        case #selector(NSResponder.insertNewline(_:)) where list.isPicking: list.pick()
        case #selector(NSResponder.cancelOperation(_:)) where list.isOpen: list.shut()
        default: return super.control(c, textView: textView, doCommandBy: s)
        }
        return true
    }
    override func viewDidHide() { super.viewDidHide(); list.shut() }
    override func ask(_ then: @escaping () -> Void) { list.shut(); super.ask(then) }
    override func stop() { list.shut(); called.namer.stop() }

    private func read() -> TermCommand {
        var c = command
        c.text = text.input.stringValue; c.name = called.value; c.group = TermFolder.settled(group.input.stringValue, groups)
        return c.tidied
    }
    override func draw() {
        let now = text.input.stringValue
        called.namer.command(now, group: TermFolder.settled(group.input.stringValue, groups), among: all, closed: closed, open: called.isOpen, writing: text.input.isActive)
        let p = read().problem
        save.dimmed = p != nil
        if looked.text != now { looked = (now, TermSecret.isIn(now)) }
        let words: String? = switch p {
        case nil: nil
        case .empty: pressed ? L("The command is missing.", "Còn thiếu lệnh.") : nil
        case .long: pressed ? L("The command is too long.", "Lệnh quá dài.") : nil
        case .control: L("One line only, plain characters.", "Chỉ một dòng, không có ký tự đặc biệt.")
        case .name: L("The name is too long.", "Tên quá dài.")
        case .group: L("The group's name is too long.", "Tên nhóm quá dài.")
        }
        func mark(_ f: TermField, _ r: TermFieldRow, _ mine: Bool) {
            f.wrong = mine && words != nil; f.input.setAccessibilityHelp(f.wrong ? words : nil)
            r.say(f.wrong ? words : nil)
        }
        mark(called.field, called, p == .name); mark(group, under, p == .group); mark(text, over, p != nil && p != .name && p != .group)
        // Commands are kept as they are typed, also a password in one.
        if !text.wrong, looked.secret { over.say(L("There is a password in it. It is kept as plain text.", "Trong lệnh có mật khẩu, lưu không mã hoá."), warns: false) }
        called.draw()
    }
    override func wrong() -> NSView? { read().problem.map { $0 == .name ? called.field : $0 == .group ? group : text } }
    override func keep() -> String? { put(read()) }
}

/// What is to become of a server's password when its form is saved.
enum TermPassChange: Equatable { case none, set(String), forget }

/// A server of one's own: where it is, who signs in, and which key file `ssh` should use. Of that file only the place is kept; a key that was
/// pasted becomes a file of the app's own when the form is saved (TermKeyIn.swift). A password goes to the Keychain and nowhere else; one
/// that is there is never brought back into the form.
final class TermServerForm: TermForm {
    private var server: TermServer
    private let others: [TermServer], put: (TermServer) -> String?
    private var address: TermField!, port: TermField!, user: TermField!, called: TermNameRow!, note: TermField!, key: TermPicker!
    private var pass: TermField!, word: TermFieldRow!, drops = false, link: [String] = []
    private var phrase: TermField!, open: TermFieldRow!, dropsKey = false, keyLink = "", looked: (path: String, locked: Bool) = ("", false)
    /// A key that is not a file yet, or not one that stays; the same with the password it gets here; and what was wrong with one that was tried.
    private var newKey: TermKeyHeld?, sealed: TermKeyHeld?, amiss: (words: String, act: Act?)?
    private struct Act { var name: String, run: () -> Void }
    /// What ssh said of the password as it stands. `turn` counts what was typed or chosen, so that a late answer is not taken for another.
    private var verdict: TermKeyCheck.Answer?, turn = 0, isBusy = false, goes = false, tells = false, soon: Timer?, lockLink = ""
    /// The clipboard still has the key that came from it.
    private var copied = -1
    var vault: TermKeyVault?
    nonisolated(unsafe) static var board = NSPasteboard.general, pause = 0.7
    /// Whether a password is kept for a key file, and was wrong; and saves what became of it.
    var ofKey: (String) -> (holds: Bool, refused: Bool) = { _ in (false, false) }, onPhrase: (TermServer, TermPassChange) -> String? = { _, _ in nil }
    private let holds: Bool, refused: Bool
    /// Saves what became of the password, after the server; and the way to the page about keys.
    var onPass: (TermServer, TermPassChange) -> String? = { _, _ in nil }, onKeys: () -> Void = {}
    private var top: TermFieldRow!, who: TermFieldRow!, lock: TermFieldRow!, more: TermFieldRow!, rest: TermMoreLine!
    /// The port, the key file and the note are there to be filled in.
    private(set) var isWhole = false

    /// `keep` saves it, and answers with what went wrong. `holds`: there is a password for it; `refused`: which the server did not take.
    init(_ look: FormLook, _ old: TermServer?, new: Bool, others: [TermServer], holds: Bool = false, refused: Bool = false, keep: @escaping (TermServer) -> String?) {
        server = old ?? TermServer(); self.others = others; put = keep; self.holds = holds; self.refused = refused; from = server.place
        super.init(look, new ? L("Add a server", "Thêm server") : L("Edit server", "Sửa server"))
        let s = server
        address = field(L("Address", "Địa chỉ"), s.address, example: L("e.g. 203.0.113.10", "VD: 203.0.113.10"), code: true, needed: true)
        user = field(L("User", "Tên đăng nhập"), s.user, example: L("e.g. deploy", "VD: deploy"), code: true)
        pass = field(L("Password", "Mật khẩu"), "", example: L("May stay empty", "Có thể để trống"), code: true, secret: true)
        word = TermFieldRow(look, pass)
        called = TermNameRow(look, field(L("Name", "Tên"), s.name, example: L("e.g. Web shop", "VD: Web bán hàng"), needed: true))
        called.onPick = { [weak self] in self?.draw() }
        port = field(L("Port", "Cổng"), s.port, example: "22", code: true)
        key = TermPicker(look, L("Key file", "File key")) { [weak self] in self?.keyItems() ?? [] }
        note = field(L("Note", "Ghi chú"), s.note, example: L("e.g. runs the shop's API", "VD: chạy API bán hàng"))
        phrase = field(L("Password of the key file", "Mật khẩu của file key"), "", example: L("May stay empty", "Có thể để trống"), code: true, secret: true)
        open = TermFieldRow(look, phrase); open.isHidden = true
        top = TermFieldRow(look, address); who = TermFieldRow(look, user); lock = TermFieldRow(look, [(port, 76), (key, nil)]); more = TermFieldRow(look, note)
        rest = TermMoreLine(look) { [weak self] in self?.unfold(); self?.port.focus() }
        lock.isHidden = true; more.isHidden = true
        key.onPaste = { [weak self] in self?.pasteKey() }
        lock.airy = true; open.airy = true
        registerForDraggedTypes([.fileURL])
        lay([top, who, word, rest, lock, open, more, called], stops: [address.input, user.input, pass.input, rest, port.input, key, phrase.input, note.input, called.field.input] + called.lines)
    }
    private func unfold() {
        guard !isWhole else { return }
        isWhole = true; rest.isHidden = true; lock.isHidden = false; more.isHidden = false
        for f in [port!, note!, phrase!] { f.moves = true }
        needsLayout = true; layoutSubtreeIfNeeded()
    }
    /// What the folded ones hold, in short.
    private var short: String {
        let p = port.input.stringValue, n = note.input.stringValue
        let held = [p.isEmpty ? "" : L("Port \(p)", "Cổng \(p)"), newKey != nil ? L("New key", "Key mới") : server.key.isEmpty ? "" : "Key " + Self.parts(server.key).0, n].filter { !$0.isEmpty }
        return held.isEmpty ? L("Port, key file, note", "Cổng, file key, ghi chú") : held.joined(separator: " · ")
    }
    required init?(coder: NSCoder) { nil }
    override var stamp: [String] { super.stamp + [server.key, drops ? "drops" : "", dropsKey ? "drops" : "", newKey.map { "\(ObjectIdentifier($0))" } ?? ""] }
    override func follow(_ old: TermForm) { if let o = old as? TermServerForm { server.key = o.server.key; drops = o.drops; dropsKey = o.dropsKey; ofKey = o.ofKey; vault = o.vault; newKey = o.newKey; amiss = o.amiss; copied = o.copied; o.newKey = nil; if o.isWhole { unfold() } }; super.follow(old) }

    private func keyItems() -> [TermChoiceItem] {
        func item(_ path: String) -> TermChoiceItem {
            let (file, folder) = Self.parts(path)
            return TermChoiceItem(title: file, detail: folder, icon: "key", on: newKey == nil && server.key == path) { [weak self] in self?.pick(path) }
        }
        var keys = TermServer.keys() + (vault?.files ?? [])
        if !server.key.isEmpty, !keys.contains(server.key) { keys.append(server.key) }
        var all = [TermChoiceItem(title: Self.usual, icon: "sparkles", on: newKey == nil && server.key.isEmpty) { [weak self] in self?.pick("") }] + keys.map(item)
        if all.count > 1 { all[1].apart = true }
        all.append(TermChoiceItem(title: L("Choose a file…", "Chọn file khác…"), icon: "folder", apart: true) { [weak self] in self?.choose() })
        all.append(TermChoiceItem(title: L("Paste a key", "Dán nội dung key"), keys: "⌘V", icon: "doc.on.clipboard") { [weak self] in self?.pasteKey() })
        return all
    }
    private static func parts(_ path: String) -> (String, String) { ((path as NSString).lastPathComponent, (path as NSString).deletingLastPathComponent) }
    private static var usual: String { L("Automatic, as ssh does", "Tự động, theo ssh") }
    private func choose() {
        let p = NSOpenPanel()
        p.showsHiddenFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = false
        p.directoryURL = URL(fileURLWithPath: NSHomeDirectory() + "/.ssh")
        p.message = L("Choose the private key file", "Chọn file key riêng (không phải file .pub)")
        guard p.runModal() == .OK, let path = p.url?.path else { return }
        bring(path)
    }

    // MARK: A key that is brought in

    /// A file that was chosen or dropped. One in a place where it stays is used where it is, and nothing about it is changed.
    func bring(_ path: String) {
        guard var b = TermKeyText.read(path) else { return refuse(L("This file cannot be read as a key.", "Không đọc được file này như một key.")) }
        defer { TermTyped.wipe(&b) }
        let name = (path as NSString).lastPathComponent, short = (path as NSString).abbreviatingWithTildeInPath
        switch TermKeyText.kind(b) {
        case .key(let locked):
            looked.path = ""   // the same name may be another file by now
            if TermKeyText.isPassing(path), vault?.isMine(path) != true { hold(b, name, locked) } else { pick(short); look(TermKeyHeld(b, name: name, locked: locked), short) }
        case .pub:
            // The key itself is most often beside it.
            let real = path.hasSuffix(".pub") ? String(path.dropLast(4)) : "", there = !real.isEmpty && FileManager.default.fileExists(atPath: real)
            guard there else { return refuse(L("This is the public half (.pub). ssh needs the private one.", "Đây là nửa công khai (.pub), cần file key riêng.")) }
            refuse(L("This is the public half.", "Đây là nửa công khai của key."), Act(name: L("Use the private one", "Dùng key riêng")) { [weak self] in self?.bring(real) })
        case .putty: refuse(Self.putty)
        case .none: refuse(L("There is no private key in this file.", "File này không phải key riêng."))
        }
    }
    private static var putty: String { L("A PuTTY key: ssh cannot read it. In PuTTYgen: Conversions, Export OpenSSH key.", "Key của PuTTY, ssh không đọc được. Trong PuTTYgen chọn Conversions, Export OpenSSH key.") }
    /// The text of a key. It is taken from the clipboard as it is and never shown.
    func pasteKey() {
        let b = Self.board
        if let f = (b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first { return bring(f.path) }
        guard var t = b.data(forType: .string).map(Array.init), !t.isEmpty else { return refuse(L("There is no key on the clipboard.", "Clipboard không có key nào.")) }
        defer { TermTyped.wipe(&t) }
        switch TermKeyText.kind(t) {
        case .key(let locked):
            guard t.count <= TermKeyText.most, var k = TermKeyText.tidied(t) else { return refuse(L("Only a part of the key was copied. Copy it from BEGIN to END.", "Key được copy còn thiếu. Hãy copy từ dòng BEGIN đến dòng END.")) }
            defer { TermTyped.wipe(&k) }
            copied = b.changeCount
            hold(k, "", locked)
        case .pub: refuse(L("This is the public half. ssh needs the private one.", "Đây là nửa công khai, cần key riêng."))
        case .putty: refuse(Self.putty)
        case .none: refuse(L("There is no private key on the clipboard.", "Clipboard không có key riêng nào."))
        }
    }
    private func refuse(_ words: String, _ act: Act? = nil) { amiss = (words, act); unfold(); draw() }
    private func hold(_ b: [UInt8], _ name: String, _ locked: Bool) {
        let k = TermKeyHeld(b, name: name, locked: locked)
        pick(""); newKey = k
        look(k)
        draw(); askPhrase()
    }
    /// Whether macOS's ssh can read it at all.
    private func look(_ k: TermKeyHeld, _ path: String = "") {
        TermKeyCheck.ask(k, []) { [weak self] a in
            if let self, a == .unread, self.newKey === k || self.newKey == nil && !path.isEmpty && self.server.key == path { self.drop() }
        }
    }
    private func drop() { pick(""); refuse(L("ssh on this Mac cannot read this key. It may be damaged or cut off.", "ssh trên máy này không đọc được key. Có thể key bị hỏng hoặc thiếu.")) }
    override func draggingEntered(_ s: any NSDraggingInfo) -> NSDragOperation {
        guard !isAsking, Self.file(s) != nil else { return [] }
        unfold(); key.isAimed = true; lock.scrollToVisible(lock.bounds)
        return .copy
    }
    override func draggingExited(_ s: (any NSDraggingInfo)?) { key.isAimed = false }
    override func draggingEnded(_ s: any NSDraggingInfo) { key.isAimed = false }
    override func performDragOperation(_ s: any NSDraggingInfo) -> Bool {
        key.isAimed = false
        guard let f = Self.file(s) else { return false }
        bring(f); return true
    }
    private static func file(_ s: any NSDraggingInfo) -> String? { (s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first?.path }

    private func read() -> TermServer {
        var s = server
        s.name = called.value; s.address = address.input.stringValue; s.port = port.input.stringValue; s.user = user.input.stringValue; s.note = note.input.stringValue
        return s.tidied
    }
    override func stop() { turn += 1; soon?.invalidate(); newKey = nil; sealed = nil; called.namer.stop(); pass.input.stringValue = ""; phrase.input.stringValue = "" }

    // MARK: The password

    /// Where it was when the form was opened: the password that is kept is for there alone.
    private let from: String
    private var isMoved: Bool { read().place != from }
    /// Of a password only what a terminal can hand on as it is.
    private var isOdd: Bool { let p = pass.input.stringValue; return p.utf8.count > TermPass.most || !TermCommand.isLine(p) }
    var change: TermPassChange {
        if !pass.input.stringValue.isEmpty { return .set(pass.input.stringValue) }
        return holds && (drops || isMoved) ? .forget : .none
    }
    private func drawPass() {
        let typed = !pass.input.stringValue.isEmpty, stays = holds && !drops && !isMoved
        pass.stand = stays ? "••••••••" : nil
        pass.wrong = typed && isOdd || stays && refused && !typed
        let here = L("Kept in this Mac's Keychain", "Lưu trong Keychain máy này")
        var words = here, act: (String, String, () -> Void)?
        if typed { words = isOdd ? L("It has characters that cannot be typed in a terminal.", "Có ký tự không gõ được trong terminal.") : here }
        else if holds, isMoved { words = L("It is another place now: Save forgets the old password.", "Nơi đăng nhập đã đổi, bấm Lưu thì mật khẩu cũ bị xoá.") }
        else if holds, drops { words = L("Forgotten when you save", "Sẽ quên khi bạn bấm Lưu"); act = (L("Keep", "Giữ lại"), "", { [weak self] in self?.drops = false; self?.draw() }) }
        else if holds {
            words = refused ? L("The server did not take it", "Server không nhận mật khẩu này") : here
            act = (L("Forget", "Quên"), L("Forget the saved password", "Quên mật khẩu đã lưu"), { [weak self] in self?.drops = true; self?.draw() })
        }
        if act == nil, !holds, !isOdd { act = (L("Use a key", "Dùng key"), L("Safer than a password: let your key in on the server", "An toàn hơn mật khẩu: cho key của bạn vào server"), { [weak self] in self?.onKeys() }) }
        word.say(words, warns: pass.wrong)
        pass.input.setAccessibilityHelp(words)
        guard link != [act?.0 ?? "", act?.1 ?? ""] else { return }
        link = [act?.0 ?? "", act?.1 ?? ""]
        word.link(act.map { a in let b = FormButton(a.0, .link, look, run: a.2); if !a.1.isEmpty { b.hint(a.1, look) }; return b })
    }
    /// Another key: what was typed was for the one before.
    private func pick(_ path: String) {
        if path != server.key || newKey != nil { phrase.input.stringValue = ""; phrase.show(); dropsKey = false }
        renew(); newKey = nil; amiss = nil; server.key = path
        draw(); askPhrase()
    }
    /// Its password is the next thing to type, unless there is one already.
    private func askPhrase() { if !open.isHidden, phrase.stand == nil, phrase.input.isBlank, window != nil { layoutSubtreeIfNeeded(); phrase.focus() } }
    /// The key that is chosen has a password of its own.
    private var isLocked: Bool {
        if let newKey { return newKey.locked }
        if looked.path != server.key { looked = (server.key, !server.key.isEmpty && TermKeyFile((server.key as NSString).expandingTildeInPath)?.isLocked == true) }
        return looked.locked
    }
    /// It has none, and can be given one: the file will be the app's own.
    private var isBare: Bool { newKey?.locked == false }
    private var takesPhrase: Bool { isLocked || isBare }
    private var isOddKey: Bool { let p = phrase.input.stringValue; return takesPhrase && (p.utf8.count > TermPass.most || !TermCommand.isLine(p)) }
    private var now: (holds: Bool, refused: Bool) { newKey == nil ? ofKey(server.key) : (false, false) }
    var keyChange: TermPassChange {
        guard isLocked else { return .none }
        if !phrase.input.stringValue.isEmpty { return .set(phrase.input.stringValue) }
        return dropsKey && now.holds ? .forget : .none
    }

    // MARK: Whether it is the right one

    private func renew() { turn += 1; soon?.invalidate(); verdict = nil; sealed = nil; isBusy = false; goes = false; tells = false }
    override func controlTextDidChange(_ n: Notification) {
        if n.object as? NSTextField === phrase.input {
            renew()
            // A pause is no reason to say that it is wrong; only that it is right.
            if isLocked, !phrase.input.isBlank {
                let t = Timer(timeInterval: Self.pause, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.test() } }
                RunLoop.main.add(t, forMode: .common); soon = t
            }
        }
        super.controlTextDidChange(n)
    }
    override func focused(_ f: TermField, _ on: Bool) {
        guard f === phrase, !on, isLocked, !phrase.input.isBlank else { return }
        tells = true; test(); draw()
    }
    private func test() {
        soon?.invalidate()
        guard isLocked, !isBusy, verdict == nil, !isOddKey, !phrase.input.stringValue.isEmpty else { return }
        var bytes = newKey == nil ? TermKeyText.read((server.key as NSString).expandingTildeInPath) : nil
        guard let k = newKey ?? bytes.map({ TermKeyHeld($0, name: "", locked: true) }) else { return }
        TermTyped.wipe(&bytes)
        let n = turn
        isBusy = true
        TermKeyCheck.ask(k, Array(phrase.input.stringValue.utf8)) { [weak self] a in if let self, n == self.turn { if a == .unread { self.drop() } else { self.verdict = a; self.settle() } } }
        draw()
    }
    private func settle() { isBusy = false; let g = goes; goes = false; if g { go() } else { draw() } }
    /// Saved only once the password is known to open the key, or a new one is on it. Nothing else in the form waits for that.
    override func go() {
        guard !isAsking, problem == nil, !isOdd, !isOddKey, !phrase.input.stringValue.isEmpty else { return super.go() }
        if isLocked, verdict == nil {
            tells = true; test()
            if isBusy { goes = true; return }
        } else if isBare, sealed == nil, let k = newKey {
            guard !isBusy else { return }
            let n = turn
            isBusy = true; draw()
            TermKeyCheck.lock(k, Array(phrase.input.stringValue.utf8)) { [weak self] s in
                guard let self, n == self.turn else { return }
                self.isBusy = false; self.sealed = s
                if s == nil { self.draw(); self.say(L("The key could not be given this password. Nothing was saved.", "Chưa đặt được mật khẩu cho key. Chưa lưu gì cả.")) } else { self.go() }
            }
            return
        }
        super.go()
    }
    private var isWrong: Bool { verdict == .wrong && tells && isLocked }

    private func drawKey() {
        if open.isHidden == takesPhrase { open.isHidden = !takesPhrase; needsLayout = true }
        drawLock()
        guard takesPhrase else { return open.spins = false }
        if !isWhole { unfold() }
        let now = now, typed = !phrase.input.stringValue.isEmpty
        phrase.name(isBare ? L("New password for the key", "Đặt mật khẩu cho key") : L("Password of the key file", "Mật khẩu của file key"), needed: false)
        phrase.stand = now.holds && !dropsKey ? "••••••••" : nil
        phrase.wrong = typed ? isOddKey || isWrong : now.holds && now.refused && !dropsKey
        open.spins = isBusy
        let here = L("Kept in this Mac's Keychain", "Lưu trong Keychain máy này")
        let words = if isOddKey { L("It has characters that cannot be typed in a terminal.", "Có ký tự không gõ được trong terminal.") }
            else if isBusy { isBare ? L("Locking the key…", "Đang khoá key…") : L("Trying it on the key…", "Đang thử với key…") }
            else if typed { isWrong ? L("This password does not open the key", "Mật khẩu này không mở được key") : verdict == .fits ? L("Right. It goes to the Keychain", "Đúng mật khẩu, sẽ lưu vào Keychain") : here }
            else if isBare { L("Without one, whoever copies the file can use the key.", "Nếu không đặt, ai lấy được file là dùng được key.") }
            else if now.holds { dropsKey ? L("Forgotten when you save", "Sẽ quên khi bạn bấm Lưu") : now.refused ? L("It did not open the file", "Mật khẩu này không mở được file") : L("Saved. Type to change it", "Đã lưu. Gõ để đổi") }
            else { here }
        open.say(words, warns: phrase.wrong)
        phrase.input.setAccessibilityHelp(words)
        let act = typed || !now.holds ? "" : dropsKey ? L("Keep", "Giữ lại") : L("Forget", "Quên")
        guard act != keyLink else { return }
        keyLink = act
        open.link(act.isEmpty ? nil : FormButton(act, .link, look) { [weak self] in self?.dropsKey.toggle(); self?.draw() })
    }
    /// The line under the key: what is wrong with it, else where it will be.
    private var lockWords: (String, warns: Bool, act: Act?)? {
        if let amiss { return (amiss.words, true, amiss.act) }
        if newKey != nil {
            let still = copied == Self.board.changeCount
            let clear = Act(name: L("Clear clipboard", "Xoá khỏi clipboard")) { [weak self] in
                if self?.copied == Self.board.changeCount { Self.board.clearContents() }
                self?.copied = -1; self?.draw()
            }
            return (L("Kept on this Mac only", "Chỉ giữ trên máy này"), false, still ? clear : nil)
        }
        if let gone { return (gone, true, nil) }
        let path = (server.key as NSString).expandingTildeInPath
        guard !server.key.isEmpty, TermKeyText.isOpen(path) else { return nil }
        return (L("Others can read this file, so ssh will not use it.", "Người khác đọc được file này nên ssh sẽ bỏ qua."), true,
                Act(name: L("Only me", "Chỉ mình tôi")) { [weak self] in
                    guard let self else { return }
                    if TermKeyText.shut(path) { self.draw() } else { self.refuse(L("Its permissions could not be changed.", "Chưa đổi được quyền của file.")) }
                })
    }
    private func drawLock() {
        let l = lockWords, act = l?.act?.name ?? ""
        guard act != lockLink else { return }
        lockLink = act
        lock.link(act.isEmpty ? nil : FormButton(act, .link, look) { [weak self] in self?.lockWords?.act?.run() })
    }
    override func draw() {
        drawPass(); drawKey()
        needsLayout = true
        let at = TermServer(address: address.input.stringValue, user: user.input.stringValue).tidied
        called.namer.set(TermNaming.server(at.address, user: at.user, among: others.filter { $0.id != server.id }))
        called.draw()
        let (file, folder) = Self.parts(server.key)
        if let newKey { key.show(newKey.name.isEmpty ? L("Pasted key", "Key vừa dán") : newKey.name, detail: "") } else { key.show(server.key.isEmpty ? Self.usual : file, detail: folder) }
        let p = problem, l = lockWords
        save.dimmed = p != nil || isOdd || isOddKey || isWrong
        let (words, view) = pressed ? Self.words(p) : (nil, .none), spot = place(view)
        for (f, r) in [(address, top), (port, lock), (user, who), (called.field, called), (note, more)] as [(TermField, TermFieldRow)] {
            f.wrong = words != nil && f === spot; f.input.setAccessibilityHelp(f.wrong ? words : nil)
            if r !== lock { r.say(f.wrong ? words : nil) }
        }
        if port.wrong || view == .key { lock.say(words) } else { lock.say(l?.0, warns: l?.warns ?? false) }
        lock.link?.isHidden = port.wrong || view == .key
        rest.say(short)
        // Something in them is to be put right.
        if rest.superview != nil, [.port, .key, .note].contains(view) || l != nil { unfold() }
        called.draw()
    }
    /// The key file was there once.
    private var gone: String? {
        server.key.isEmpty || FileManager.default.fileExists(atPath: (server.key as NSString).expandingTildeInPath) ? nil
            : L("The key file is not there any more.", "Không còn thấy file key này.")
    }
    private enum Spot { case none, name, address, port, user, key, note }
    private func place(_ s: Spot) -> NSView? { switch s { case .none: nil; case .name: called.field; case .address: address; case .port: port; case .user: user; case .key: key; case .note: note } }
    private static func words(_ p: TermServer.Problem?) -> (String?, Spot) {
        switch p {
        case nil: (nil, .none)
        case .noName: (L("The name is missing.", "Còn thiếu tên."), .name)
        case .name: (L("The name is too long.", "Tên quá dài."), .name)
        case .taken: (L("Another server has this name.", "Đã có server khác tên này."), .name)
        case .noAddress: (L("The address is missing.", "Còn thiếu địa chỉ."), .address)
        case .address: (L("A name or an IP only, no spaces or slashes.", "Chỉ gồm tên miền hoặc IP, không có dấu cách hay gạch chéo."), .address)
        case .port: (L("The port is a number from 1 to 65535.", "Cổng là số từ 1 đến 65535."), .port)
        case .user: (L("It has characters that cannot be used.", "Có ký tự không dùng được."), .user)
        case .key: (L("ssh cannot take this path: move the key where the name has no % $ \\ or quotes.", "ssh không nhận đường dẫn này. Hãy để key ở chỗ không có ký tự % $ \\ hay dấu nháy."), .key)
        case .note: (L("The note is too long.", "Ghi chú quá dài."), .note)
        }
    }
    private var problem: TermServer.Problem? {
        var s = read()
        if newKey != nil { s.key = "" }
        guard s.problem(among: others) == .noName else { return s.problem(among: others) }
        s.name = s.id   // the name is last in the form, so the rest is asked for first
        return s.problem(among: others) ?? .noName
    }
    override func wrong() -> NSView? { place(Self.words(problem).1) ?? (isOdd ? pass : isOddKey || isWrong ? phrase : nil) }
    override func keep() -> String? {
        let before = server.key
        var made: String?
        if let k = newKey {
            let name = k.name.isEmpty ? "key-" + read().address : k.name
            guard let vault, let path = vault.put((sealed ?? k).bytes, name: name) else { return L("The key could not be written to the disk. Nothing was saved.", "Chưa ghi được key vào ổ đĩa. Chưa lưu gì cả.") }
            server.key = path; newKey = nil; looked.path = ""
            let s = read(), c = change, p = keyChange
            guard let wrong = put(s) else { sealed = nil; let a = onPass(s, c), b = onPhrase(s, p); return a ?? b }
            _ = vault.remove(path)
            server.key = before; newKey = k; looked.path = ""
            return wrong
        }
        let s = read(), c = change, k = keyChange
        guard let wrong = put(s) else { let a = onPass(s, c), b = onPhrase(s, k); return a ?? b }
        return wrong
    }
}
