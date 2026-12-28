import AppKit

// The terminal's small forms, over its window: view log, a server, a command, how much to keep.

/// What they share: the ground, the title, the rows, one line that says what is wrong, and the two buttons.
class TermSheet: NSWindow, PopupWindow, NSTextFieldDelegate {
    static let width: CGFloat = 480, inner = width - 44
    let look: FormLook
    private var boxes: [(NSTextField, FormBox)] = []
    private(set) var run: FormButton!
    private let hint = NSTextField(wrappingLabelWithString: "")
    override var canBecomeKey: Bool { true }

    init(_ look: FormLook, _ name: String) {
        self.look = look
        super.init(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 420), styleMask: [.borderless], backing: .buffered, defer: true)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = true
        preventsApplicationTerminationWhenModal = false   // an open form must not keep Dev Buddy from quitting or updating
        appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        title = name
    }

    // MARK: Parts

    func label(_ s: String, _ size: CGFloat = 12, _ weight: NSFont.Weight = .medium, quiet: Bool = false) -> NSTextField {
        let t = quiet ? NSTextField(wrappingLabelWithString: s) : NSTextField(labelWithString: s)
        t.font = look.font(size, weight); t.textColor = quiet ? look.quiet : look.ink
        t.isSelectable = false; t.preferredMaxLayoutWidth = Self.inner
        return t
    }
    func dress(_ f: NSTextField, _ text: String, example: String, code: Bool, says: String) -> FormBox {
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = code ? .monospacedSystemFont(ofSize: 13, weight: .regular) : look.font(13); f.textColor = look.ink
        f.cell?.isScrollable = true; f.cell?.wraps = false; f.cell?.usesSingleLineMode = true
        f.isAutomaticTextCompletionEnabled = false
        f.delegate = self
        f.stringValue = text
        f.setAccessibilityLabel(says)
        self.example(f, example)
        let b = FormBox(f, look)
        boxes.append((f, b))
        return b
    }
    func example(_ f: NSTextField, _ s: String) {
        f.placeholderAttributedString = NSAttributedString(string: s, attributes: [.font: f.font!, .foregroundColor: look.quiet])
    }
    /// A label over its field, as wide as told or as there is room.
    func field(_ name: String, _ box: NSView, width: CGFloat? = nil) -> NSStackView {
        let s = NSStackView(views: [label(name), box])
        s.orientation = .vertical; s.alignment = .leading; s.spacing = 6
        box.widthAnchor.constraint(equalTo: s.widthAnchor).isActive = true
        if let width { s.widthAnchor.constraint(equalToConstant: width).isActive = true }
        return s
    }

    /// Puts the form together. `rows`: each with the room under it, and whether it takes the whole width.
    func lay(lead: String, _ rows: [(view: NSView, after: CGFloat, wide: Bool)], action: String) {
        let ground = NSView()
        ground.wantsLayer = true
        ground.layer?.backgroundColor = look.shade(look.dark ? 0.04 : 0).cgColor
        ground.layer?.cornerRadius = min(look.corner, 16); ground.layer?.borderWidth = 1; ground.layer?.borderColor = look.shade(0.2).cgColor
        contentView = ground
        hint.font = look.font(12); hint.textColor = look.warn; hint.isSelectable = false; hint.preferredMaxLayoutWidth = Self.inner
        run = FormButton(action, .primary, look) { [weak self] in self?.go() }
        run.keyEquivalent = "\r"
        let cancel = FormButton(L("Cancel", "Huỷ"), .plain, look) { [weak self] in self?.finish() }
        cancel.keyEquivalent = "\u{1b}"
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [gap, cancel, run]); foot.spacing = 8
        let head = label(title, 17, .semibold), under = label(lead, 12, .regular, quiet: true)
        let all = [(head, 2, false), (under, 16, false)] + rows.map { ($0.view, $0.after, $0.wide) } + [(hint, 8, false), (foot, 0, true)] as [(NSView, CGFloat, Bool)]
        let stack = NSStackView(views: all.map(\.0))
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6
        for (v, room, wide) in all {
            stack.setCustomSpacing(room, after: v)
            if wide { v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: 22), stack.widthAnchor.constraint(equalToConstant: Self.inner),
            stack.topAnchor.constraint(equalTo: ground.topAnchor, constant: 20), stack.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -20),
            hint.heightAnchor.constraint(greaterThanOrEqualToConstant: 16),
        ])
    }

    /// What is wrong, and at which field; nil: nothing.
    func say(_ words: String?, at f: NSTextField? = nil) {
        hint.stringValue = words ?? ""
        for (g, b) in boxes { b.tone = words != nil && g === f ? .warn : .quiet }
        f?.setAccessibilityHelp(words)
        fit()
    }
    /// As tall as what is in it; the top edge stays where it is.
    func fit() {
        contentView?.layoutSubtreeIfNeeded()
        if let h = contentView?.fittingSize.height, abs(h - frame.height) > 0.5 {
            var f = frame; f.origin.y += f.height - h; f.size = NSSize(width: Self.width, height: h); setFrame(f, display: true)
        }
    }

    // MARK: Keys

    override func makeFirstResponder(_ r: NSResponder?) -> Bool {
        let done = super.makeFirstResponder(r)
        for (f, b) in boxes { b.focused = f.currentEditor() != nil }
        return done
    }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.insertNewline(_:)) { go(); return true }
        if s == #selector(NSResponder.cancelOperation(_:)) { finish(); return true }
        return false
    }
    override func cancelOperation(_ sender: Any?) { finish() }
    /// The main button.
    func go() {}
    func focusFirst() {}
    func finish() { sheetParent?.endSheet(self); orderOut(nil) }
}

/// "View log": what to follow, and the command it makes. Nothing runs until Run is pressed.
final class TermLogSheet: TermSheet {
    private static var last = LogCommand(source: .docker, name: "")
    private var command = TermLogSheet.last { didSet { Self.last = command; draw() } }
    private let name = NSTextField(), preview = NSTextField(wrappingLabelWithString: "")
    private var above: NSTextField!, picks: [TermChoice] = [], lines: TermChoice!, errors: TermChoice!
    private var touched = false
    /// Why it cannot run in this tab just now.
    var blocked: () -> String? = { nil } { didSet { draw() } }
    var onRun: (String) -> Void = { _ in }

    init(_ look: FormLook, place: String) {
        super.init(look, L("View log", "Xem log"))
        let names: [(LogCommand.Source, String, String)] = [(.docker, "Docker", "shippingbox"), (.pm2, "pm2", "square.stack.3d.up"), (.journal, "journalctl", "gearshape"), (.file, L("File", "File"), "doc.text")]
        picks = names.map { s, n, i in TermChoice(n, icon: i, look, radio: true) { [weak self] in self?.command.source = s; self?.focusFirst() } }
        let chips = NSStackView(views: picks); chips.spacing = 6
        let box = dress(name, command.name, example: "", code: true, says: "")
        lines = TermChoice(L("Last \(LogCommand.lines) lines", "\(LogCommand.lines) dòng gần nhất"), icon: nil, look, radio: false) { [weak self] in self?.command.lastLines.toggle() }
        errors = TermChoice(L("Errors only", "Chỉ dòng lỗi"), icon: nil, look, radio: false) { [weak self] in self?.command.errorsOnly.toggle() }
        errors.toolTip = L("Filtered on the server, so only those lines are sent", "Lọc ngay trên server, chỉ dòng lỗi được gửi về")
        let options = NSStackView(views: [lines, errors]); options.spacing = 6
        preview.font = .monospacedSystemFont(ofSize: 12, weight: .regular); preview.isSelectable = true
        preview.preferredMaxLayoutWidth = Self.width - 68; preview.maximumNumberOfLines = 6
        preview.lineBreakMode = .byCharWrapping
        let well = NSView(); well.wantsLayer = true
        well.layer?.backgroundColor = look.field.cgColor; well.layer?.cornerRadius = min(look.small, 8)
        preview.translatesAutoresizingMaskIntoConstraints = false
        well.addSubview(preview)
        NSLayoutConstraint.activate([
            preview.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: 12), preview.trailingAnchor.constraint(equalTo: well.trailingAnchor, constant: -12),
            preview.topAnchor.constraint(equalTo: well.topAnchor, constant: 10), preview.bottomAnchor.constraint(equalTo: well.bottomAnchor, constant: -10),
        ])
        above = label("")
        lay(lead: L("In tab: \(place)", "Trong tab: \(place)"),
            [(label(L("From", "Nguồn")), 6, false), (chips, 14, false), (above, 6, false), (box, 10, true), (options, 16, false),
             (label(L("Command", "Lệnh sẽ chạy")), 6, false), (well, 8, true)], action: L("Run", "Chạy"))
        draw()
    }

    override func focusFirst() { _ = makeFirstResponder(name) }
    func controlTextDidChange(_ n: Notification) { touched = true; command.name = name.stringValue }

    private func draw() {
        guard run != nil else { return }
        for (p, s) in zip(picks, LogCommand.Source.allCases) { p.on = command.source == s }
        lines.on = command.lastLines; errors.on = command.errorsOnly
        let (what, eg) = switch command.source {
        case .docker: (L("Container", "Tên container"), L("e.g. api", "VD: api"))
        case .pm2: (L("pm2 app", "Tên app pm2"), L("e.g. web", "VD: web"))
        case .journal: (L("Service", "Tên service"), L("e.g. nginx", "VD: nginx"))
        case .file: (L("File path", "Đường dẫn file"), L("e.g. /var/log/app.log", "VD: /var/log/app.log"))
        }
        above.stringValue = what
        name.setAccessibilityLabel(what)
        example(name, eg)
        let words = command.text, wall = blocked()
        preview.stringValue = words ?? L("Fill in the name to see the command.", "Điền tên để xem lệnh.")
        preview.textColor = words == nil ? look.quiet : look.ink
        let wrong: String? = switch command.problem {
        case .control: L("The name has characters that cannot be typed.", "Tên có ký tự không dùng được.")
        case .dash: L("A name cannot start with a dash.", "Tên không được bắt đầu bằng dấu gạch ngang.")
        case .long: L("The name is too long.", "Tên quá dài.")
        case .empty: touched ? L("The name is missing.", "Còn thiếu tên.") : nil
        case nil: nil
        }
        run.dimmed = words == nil || wall != nil
        say(wall ?? wrong, at: wall == nil ? name : nil)
    }
    override func go() {
        touched = true; draw()
        guard blocked() == nil, let words = command.text else { focusFirst(); return }
        finish()
        onRun(words)
    }
}

/// A server of one's own: where it is, who signs in, and which key file `ssh` should use.
final class TermServerSheet: TermSheet {
    private var server: TermServer
    private let others: [TermServer], keep: (TermServer) -> String?
    private let name = NSTextField(), address = NSTextField(), port = NSTextField(), user = NSTextField(), note = NSTextField()
    private var key: TermPicker!, pressed = false

    /// `keep` saves it, and answers with what went wrong.
    init(_ look: FormLook, _ old: TermServer?, new: Bool, others: [TermServer], keep: @escaping (TermServer) -> String?) {
        server = old ?? TermServer(); self.others = others; self.keep = keep
        super.init(look, new ? L("Add a server", "Thêm server") : L("Edit server", "Sửa server"))
        let s = server
        let top = dress(name, s.name, example: L("e.g. Web shop", "VD: Web bán hàng"), code: false, says: L("Name", "Tên"))
        let where_ = dress(address, s.address, example: L("e.g. 203.0.113.10", "VD: 203.0.113.10"), code: true, says: L("Address", "Địa chỉ"))
        let door = dress(port, s.port, example: "22", code: true, says: L("Port", "Cổng"))
        let who = dress(user, s.user, example: L("e.g. deploy", "VD: deploy"), code: true, says: L("User", "Tên đăng nhập"))
        let more = dress(note, s.note, example: L("e.g. runs the shop's API", "VD: chạy API bán hàng"), code: false, says: L("Note", "Ghi chú"))
        key = TermPicker(look, L("Key file", "File key")) { [weak self] in self?.keyItems() ?? [] }
        let line = NSStackView(views: [field(L("Address *", "Địa chỉ *"), where_), field(L("Port", "Cổng"), door, width: 92)])
        line.spacing = 10
        lay(lead: L("Only the place of the key file is kept. macOS's ssh reads the key and asks for any password.",
                    "Chỉ nhớ file key nằm ở đâu. Việc đọc key và hỏi mật khẩu là của ssh trên máy."),
            [(field(L("Name *", "Tên *"), top), 12, true), (line, 12, true), (field(L("User", "Tên đăng nhập"), who), 12, true),
             (field(L("Key", "Key"), key), 12, true), (field(L("Note", "Ghi chú"), more), 8, true)], action: L("Save", "Lưu"))
        draw()
    }
    override func focusFirst() { _ = makeFirstResponder(name) }

    private func keyItems() -> [TermChoiceItem] {
        func item(_ path: String) -> TermChoiceItem {
            let (file, folder) = Self.parts(path)
            return TermChoiceItem(title: file, detail: folder, icon: "key", on: server.key == path) { [weak self] in self?.server.key = path; self?.draw() }
        }
        var keys = TermServer.keys()
        if !server.key.isEmpty, !keys.contains(server.key) { keys.append(server.key) }
        var all = [TermChoiceItem(title: Self.usual, icon: "sparkles", on: server.key.isEmpty) { [weak self] in self?.server.key = ""; self?.draw() }] + keys.map(item)
        if all.count > 1 { all[1].apart = true }
        all.append(TermChoiceItem(title: L("Choose a file…", "Chọn file khác…"), icon: "folder", apart: true) { [weak self] in self?.choose() })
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
        // The public half was picked: the key itself is beside it.
        let real = path.hasSuffix(".pub") && FileManager.default.fileExists(atPath: String(path.dropLast(4))) ? String(path.dropLast(4)) : path
        server.key = (real as NSString).abbreviatingWithTildeInPath
        draw()
    }

    func controlTextDidChange(_ n: Notification) { draw() }
    private func read() -> TermServer {
        var s = server
        s.name = name.stringValue; s.address = address.stringValue; s.port = port.stringValue; s.user = user.stringValue; s.note = note.stringValue
        return s.tidied
    }
    private func draw() {
        guard run != nil else { return }
        let (file, folder) = Self.parts(server.key)
        key.show(server.key.isEmpty ? Self.usual : file, detail: folder, icon: server.key.isEmpty ? "sparkles" : "key")
        let s = read(), p = s.problem(among: others)
        run.dimmed = p != nil
        if !pressed { say(gone) } else { let (w, f) = words(p); say(w ?? gone, at: f) }
    }
    /// The key file was there once.
    private var gone: String? {
        server.key.isEmpty || FileManager.default.fileExists(atPath: (server.key as NSString).expandingTildeInPath) ? nil
            : L("The key file is not there any more.", "Không còn thấy file key này.")
    }
    private func words(_ p: TermServer.Problem?) -> (String?, NSTextField?) {
        switch p {
        case nil: (nil, nil)
        case .noName: (L("The name is missing.", "Còn thiếu tên."), name)
        case .name: (L("The name is too long.", "Tên quá dài."), name)
        case .taken: (L("Another server has this name.", "Đã có server khác tên này."), name)
        case .noAddress: (L("The address is missing.", "Còn thiếu địa chỉ."), address)
        case .address: (L("The address is a name or an IP only, no spaces or slashes.", "Địa chỉ chỉ gồm tên miền hoặc IP, không có dấu cách hay gạch chéo."), address)
        case .port: (L("The port is a number from 1 to 65535.", "Cổng là số từ 1 đến 65535."), port)
        case .user: (L("The user has characters that cannot be used.", "Tên đăng nhập có ký tự không dùng được."), user)
        case .key: (L("ssh cannot take this path: move the key where the name has no % $ \\ or quotes.", "ssh không nhận đường dẫn này. Hãy để key ở chỗ không có ký tự % $ \\ hay dấu nháy."), nil)
        case .note: (L("The note is too long.", "Ghi chú quá dài."), note)
        }
    }
    override func go() {
        pressed = true; draw()
        let s = read()
        guard s.problem(among: others) == nil else { if let f = words(s.problem(among: others)).1 { _ = makeFirstResponder(f) }; return }
        if let wrong = keep(s) { return say(wrong) }
        finish()
    }
}

/// A command to keep.
final class TermCommandSheet: TermSheet {
    private var command: TermCommand
    private let keep: (TermCommand) -> String?
    private let text = NSTextField(), name = NSTextField(), group = NSTextField()
    private var runs: TermChoice!, pressed = false

    init(_ look: FormLook, _ old: TermCommand, new: Bool, groups: [String], keep: @escaping (TermCommand) -> String?) {
        command = old; self.keep = keep
        super.init(look, new ? L("Save a command", "Lưu một lệnh") : L("Edit command", "Sửa lệnh"))
        let what = dress(text, old.text, example: "docker ps", code: true, says: L("Command", "Lệnh"))
        let called = dress(name, old.name, example: L("e.g. Running containers", "VD: Container đang chạy"), code: false, says: L("Name", "Tên"))
        runs = TermChoice(L("Run at once when clicked", "Bấm là chạy ngay"), icon: nil, look, radio: false) { [weak self] in self?.command.runs.toggle(); self?.draw() }
        runs.toolTip = L("Off: the command is typed and you press Return", "Tắt: lệnh được gõ sẵn, bạn nhấn Return")
        let into = dress(group, old.group, example: L("e.g. Docker", "VD: Docker"), code: false, says: L("Group", "Nhóm"))
        var known: FormButton!
        known = FormButton("", .plain, look, icon: "chevron.down") { [weak self] in
            TermMenu.open(groups.map { g in TermChoiceItem(title: g, icon: "folder", on: self?.group.stringValue == g) { self?.group.stringValue = g; self?.draw() } }, under: known, width: 220, look)
        }
        known.setAccessibilityLabel(L("Groups there are", "Các nhóm đã có")); known.toolTip = L("Groups there are", "Các nhóm đã có")
        known.isHidden = groups.isEmpty
        known.widthAnchor.constraint(equalToConstant: 40).isActive = true
        let line = NSStackView(views: [into, known]); line.spacing = 8
        lay(lead: L("Kept as plain text on this Mac, so leave passwords out.", "Lưu dạng chữ thường trên máy này, đừng để mật khẩu trong lệnh."),
            [(field(L("Command *", "Lệnh *"), what), 12, true), (field(L("Name", "Tên"), called), 12, true), (field(L("Group", "Nhóm"), line), 12, true), (runs, 8, false)], action: L("Save", "Lưu"))
        draw()
    }
    override func focusFirst() { _ = makeFirstResponder(text) }
    func controlTextDidChange(_ n: Notification) { draw() }
    private func read() -> TermCommand { var c = command; c.text = text.stringValue; c.name = name.stringValue; c.group = group.stringValue; return c.tidied }
    private func draw() {
        guard run != nil else { return }
        runs.on = command.runs
        let p = read().problem
        run.dimmed = p != nil
        let (words, at): (String?, NSTextField?) = switch p {
        case nil: (nil, nil)
        case .empty: (L("The command is missing.", "Còn thiếu lệnh."), text)
        case .long: (L("The command is too long.", "Lệnh quá dài."), text)
        case .control: (L("One line only, plain characters.", "Chỉ một dòng, không có ký tự đặc biệt."), text)
        case .name: (L("The name is too long.", "Tên quá dài."), name)
        case .group: (L("The group's name is too long.", "Tên nhóm quá dài."), group)
        }
        say(pressed || p == .control ? words : nil, at: at)
    }
    override func go() {
        pressed = true; draw()
        let c = read()
        guard c.problem == nil else { _ = makeFirstResponder(c.problem == .name ? name : c.problem == .group ? group : text); return }
        if let wrong = keep(c) { return say(wrong) }
        finish()
    }
}

/// One name: of a tab, or of a group to keep.
final class TermNameSheet: TermSheet {
    private let name = NSTextField(), needed: Bool, most: Int, keep: (String) -> String?
    private var pressed = false
    init(_ look: FormLook, _ title: String, _ lead: String, _ old: String, needed: Bool, example: String = L("e.g. Shop servers", "VD: Cụm bán hàng"), most: Int = 60, keep: @escaping (String) -> String?) {
        self.needed = needed; self.most = most; self.keep = keep
        super.init(look, title)
        let box = dress(name, old, example: example, code: false, says: L("Name", "Tên"))
        lay(lead: lead, [(field(needed ? L("Name *", "Tên *") : L("Name", "Tên"), box), 8, true)], action: L("Save", "Lưu"))
        check()
    }
    override func focusFirst() { _ = makeFirstResponder(name) }
    func controlTextDidChange(_ n: Notification) { check() }
    private var words: String { name.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    @discardableResult
    private func check() -> Bool {
        let wrong = needed && words.isEmpty ? L("The name is missing.", "Còn thiếu tên.") : words.count > most || !TermCommand.isLine(words) ? L("The name is too long.", "Tên quá dài.") : nil
        run.dimmed = wrong != nil
        say(pressed || !words.isEmpty ? wrong : nil, at: name)
        return wrong == nil
    }
    override func go() {
        pressed = true
        guard check() else { return focusFirst() }
        if let wrong = keep(words) { return say(wrong) }
        finish()
    }
}

/// The theme, and how much of a log a screen keeps.
final class TermKeepSheet: TermSheet {
    private var keep: TermKeep, theme = TermTheme.saved
    private var cards: [TermThemeCard] = [], lines: [TermChoice] = [], sizes: [TermChoice] = []
    private let onSave: (TermKeep, TermTheme) -> Void

    init(_ look: FormLook, _ now: TermKeep, app: FormLook, onKeys: @escaping () -> Void, onSave: @escaping (TermKeep, TermTheme) -> Void) {
        keep = now; self.onSave = onSave
        super.init(look, L("Settings", "Cài đặt"))
        cards = TermTheme.allCases.map { t in TermThemeCard(t, app: app, look) { [weak self] in self?.theme = t; self?.draw() } }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.groupingSeparator = L(",", ".")
        lines = TermKeep.lineSteps.map { n in TermChoice(f.string(from: n as NSNumber)!, icon: "text.alignleft", look, radio: true) { [weak self] in self?.keep.lines = n; self?.draw() } }
        sizes = TermKeep.megabyteSteps.map { n in TermChoice("\(n) MB", icon: "memorychip", look, radio: true) { [weak self] in self?.keep.megabytes = n; self?.draw() } }
        let a = NSStackView(views: lines), b = NSStackView(views: sizes), c = NSStackView(views: cards)
        a.spacing = 6; b.spacing = 6; c.spacing = 10; c.distribution = .fillEqually
        let keys = FormButton(TermKeys.name(.keys) + "  " + TermKeys.label(.keys), .plain, look, icon: "keyboard") { [weak self] in self?.finish(); onKeys() }
        lay(lead: L("A screen's log is in memory only. When either limit is reached, the oldest lines go.",
                    "Log của mỗi màn chỉ nằm trong RAM. Chạm một trong hai mức thì dòng cũ nhất bị bỏ."),
            [(label(L("Colours", "Màu")), 6, false), (c, 16, true), (label(L("Lines, at most", "Số dòng tối đa")), 6, false), (a, 14, false),
             (label(L("Memory, at most", "RAM tối đa")), 6, false), (b, 12, false), (keys, 4, false)], action: L("Save", "Lưu"))
        draw()
    }
    override func focusFirst() { _ = makeFirstResponder(run) }
    private func draw() {
        for c in cards { c.on = c.theme == theme }
        for (n, c) in zip(TermKeep.lineSteps, lines) { c.on = n == keep.lines }
        for (n, c) in zip(TermKeep.megabyteSteps, sizes) { c.on = n == keep.megabytes }
        fit()
    }
    override func go() { finish(); onSave(keep, theme) }
}

/// A theme, shown as a few lines of a terminal in its colours.
final class TermThemeCard: NSButton {
    let theme: TermTheme
    private let look: FormLook, colours: TermColours, run: () -> Void
    var on = false { didSet { setAccessibilityValue(on ? 1 : 0); needsDisplay = true } }
    init(_ theme: TermTheme, app: FormLook, _ look: FormLook, run: @escaping () -> Void) {
        self.theme = theme; self.look = look; self.run = run
        colours = theme.terminal(theme.look(app))
        super.init(frame: .zero)
        title = theme.title
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(.radioButton); setAccessibilityLabel(theme.title)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { wantsLayer = true; TermMotion.tap(self); run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override var intrinsicContentSize: NSSize { NSSize(width: 138, height: 92) }
    override func draw(_ dirtyRect: NSRect) {
        let well = NSRect(x: 1, y: 1, width: bounds.width - 2, height: 64), p = NSBezierPath(roundedRect: well, xRadius: min(look.small, 8), yRadius: min(look.small, 8))
        colours.ground.setFill(); p.fill()
        let focused = window?.firstResponder === self
        (focused ? look.accent : on ? look.ink : look.edge).setStroke(); p.lineWidth = on || focused ? 2 : 1; p.stroke()
        func named(_ i: Int) -> NSColor { let v = colours.named[i]; return NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
        let rows: [[(String, NSColor)]] = [[("$ ", named(2)), ("ls", colours.ink)], [("api ", named(4)), ("web ", named(6)), ("run.sh", named(2))], [("WARN ", named(3)), ("ERROR", named(1))]]
        for (i, row) in rows.enumerated() {
            let t = NSMutableAttributedString()
            for (s, c) in row { t.append(NSAttributedString(string: s, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular), .foregroundColor: c])) }
            t.draw(at: NSPoint(x: 11, y: 10 + CGFloat(i) * 15))
        }
        let mark = on ? look.icon("checkmark", 10.5, look.ink, .bold) : nil
        let t = NSAttributedString(string: title, attributes: [.font: look.font(12.5, on ? .semibold : .regular), .foregroundColor: look.ink])
        mark?.draw(in: NSRect(x: 4, y: 75, width: mark!.size.width, height: mark!.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        t.draw(at: NSPoint(x: mark == nil ? 4 : 20, y: 72))
    }
}

/// A field that opens a menu: what is chosen, and an arrow.
final class TermPicker: NSButton {
    private let look: FormLook, items: () -> [TermChoiceItem]
    private var icon = "", detail = ""
    private var open = false { didSet { needsDisplay = true } }
    init(_ look: FormLook, _ says: String, items: @escaping () -> [TermChoiceItem]) {
        self.look = look; self.items = items
        super.init(frame: .zero)
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(.popUpButton); setAccessibilityLabel(says)
    }
    required init?(coder: NSCoder) { nil }
    func show(_ s: String, detail: String, icon: String) {
        title = s; self.icon = icon; self.detail = detail
        toolTip = detail.isEmpty ? s : detail + "/" + s
        setAccessibilityValue(toolTip); needsDisplay = true
    }
    @objc private func pressed() {
        guard !open else { return }
        window?.makeFirstResponder(self)
        open = true
        TermMenu.open(items(), under: self, width: bounds.width, look) { [weak self] in self?.open = false }
    }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func keyDown(with e: NSEvent) { if [36, 76, 125].contains(e.keyCode) { performClick(nil) } else { super.keyDown(with: e) } }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 34) }
    override func draw(_ dirtyRect: NSRect) {
        let focused = open || window?.firstResponder === self, p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: look.small, yRadius: look.small)
        look.field.setFill(); p.fill()
        (focused ? look.accent : look.edge).setStroke(); p.lineWidth = focused ? 2 : 1; p.stroke()
        func put(_ name: String, _ x: CGFloat, _ size: CGFloat) {
            guard let i = look.icon(name, size, look.quiet) else { return }
            i.draw(in: NSRect(x: x + (16 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        put(icon, 10, 11.5); put(open ? "chevron.up" : "chevron.down", bounds.width - 27, 10)
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingMiddle
        let t = NSAttributedString(string: title, attributes: [.font: look.font(13), .foregroundColor: look.ink, .paragraphStyle: style]), h = t.size().height
        var right = bounds.width - 34
        if !detail.isEmpty {
            let d = NSAttributedString(string: detail, attributes: [.font: look.font(12), .foregroundColor: look.quiet, .paragraphStyle: style]), s = d.size(), w = min(s.width + 1, bounds.width * 0.45)
            d.draw(in: NSRect(x: right - w, y: ((bounds.height - s.height) / 2).rounded(), width: w, height: s.height))
            right -= w + 10
        }
        t.draw(in: NSRect(x: 32, y: ((bounds.height - h) / 2).rounded(), width: max(0, right - 32), height: h))
    }
}

/// One of several (radio) or a switch of its own, with a mark that is not only a colour.
final class TermChoice: NSButton {
    private let look: FormLook, icon: String?, radio: Bool, run: () -> Void
    var on = false { didSet { setAccessibilityValue(on ? 1 : 0); invalidateIntrinsicContentSize(); needsDisplay = true } }
    /// Only its sign, where there is no room for the words.
    var brief = false { didSet { if brief != oldValue { invalidateIntrinsicContentSize(); needsDisplay = true } } }
    init(_ title: String, icon: String?, _ look: FormLook, radio: Bool, run: @escaping () -> Void) {
        self.look = look; self.icon = icon; self.radio = radio; self.run = run
        super.init(frame: .zero)
        self.title = title
        isBordered = false; focusRingType = .none
        target = self; action = #selector(pressed)
        setAccessibilityRole(radio ? .radioButton : .checkBox)
        setAccessibilityLabel(title)
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { wantsLayer = true; TermMotion.tap(self); run() }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
    override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
    private var words: NSAttributedString { NSAttributedString(string: title, attributes: [.font: look.font(12.5, .medium), .foregroundColor: look.ink]) }
    override var intrinsicContentSize: NSSize { NSSize(width: brief ? 38 : (words.size().width + 40).rounded(.up), height: 30) }
    override func draw(_ dirtyRect: NSRect) {
        let r = look.small == 0 ? 0 : bounds.height / 2, p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r)
        if on, radio || brief { look.shade(0.14).setFill(); p.fill() }
        let focused = window?.firstResponder === self
        (focused ? look.accent : on ? look.ink : look.edge).setStroke()
        p.lineWidth = focused ? 2 : 1; p.stroke()
        let name = brief ? "keyboard" : icon ?? (on ? "checkmark.square" : "square")
        if let i = look.icon(name, 11.5, on ? look.ink : look.quiet) {
            i.draw(in: NSRect(x: (brief ? 12 : 11) + (14 - i.size.width) / 2, y: (bounds.height - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if brief { return }
        let t = words
        t.draw(at: NSPoint(x: 29, y: ((bounds.height - t.size().height) / 2).rounded()))
    }
}
