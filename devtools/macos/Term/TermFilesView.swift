import AppKit

// The page of files: two columns that work alike. Things go across by dragging, or with the button that comes when
// something is picked.

final class TermFilesView: NSView {
    var onTerminal: (TermSession.Kind) -> Void = { _ in }
    /// Questions, and what went wrong, are the window's to show.
    weak var host: TermWindow?
    private let look: FormLook
    private(set) var left: FileColumn!, right: FileColumn!
    private(set) var desk: FileDesk?
    private let line = NSView()

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.ground.cgColor; layer?.masksToBounds = true
        line.wantsLayer = true; line.layer?.backgroundColor = look.shade(0.12).cgColor
        left = FileColumn(.mac, look, self); right = FileColumn(.server, look, self)
        for v in [left, right, line] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func show(_ d: FileDesk?) {
        guard d !== desk else { return }
        left.stopTyping(); right.stopTyping()
        desk?.onChange = { _ in }
        desk = d
        d?.onChange = { [weak self] s in self?.column(s).refresh() }
        left.refresh(); right.refresh()
    }
    func column(_ s: FileDesk.Side) -> FileColumn { s == .mac ? left : right }
    func focus() { window?.makeFirstResponder(desk?[.server].trouble == nil ? right.table : left.table) }

    // MARK: Asking first

    /// What is dropped or sent across: asks when names are taken, then starts.
    func send(_ names: [String], from folder: String, to side: FileDesk.Side, into: String) {
        guard let desk, !names.isEmpty else { return }
        desk.taken(names, on: side, in: into) { [weak self] r in
            guard let self, let host = self.host, self.desk === desk else { return }
            switch r {
            case .failure(let e): self.host?.tell(FileDesk.words(e as? FileTrouble ?? .garbled))
            case .success(let there):
                let low = Set(there.map { $0.lowercased() }), same = names.filter { side == .mac ? low.contains($0.lowercased()) : there.contains($0) }
                let plain = names.map { (old: $0, new: $0) }
                guard !same.isEmpty else { return desk.copy(to: side, from: folder, names: plain, into: into, over: false) }
                let both: () -> Void = {
                    var all = there
                    let free = names.map { n -> (old: String, new: String) in
                        let new = same.contains(n) ? FileCopy.free(n, among: all) : n
                        all.insert(new)
                        return (n, new)
                    }
                    desk.copy(to: side, from: folder, names: free, into: into, over: false)
                }
                host.ask(TermQuestion(head: L("Copy files", "Chép file"),
                    title: same.count == 1 ? L("“\(Self.short(same[0]))” is there already", "Đã có “\(Self.short(same[0]))” ở đó") : L("\(same.count) of these are there already", "\(same.count) mục đã có ở đó"),
                    words: L("Replacing cannot be undone. A folder is filled up: files of the same name in it are replaced, the others stay.",
                             "Thay thế rồi thì không lấy lại được bản cũ. Với thư mục: file trùng tên bên trong bị thay, file khác giữ nguyên."),
                    acts: [.init(name: L("Keep both", "Giữ cả hai"), safe: true, run: both),
                           .init(name: L("Replace", "Thay thế")) { desk.copy(to: side, from: folder, names: plain, into: into, over: true) }],
                    stands: { [weak self] in self?.desk === desk }))
            }
        }
    }
    static func short(_ s: String) -> String { let r = FileItem.readable(s); return r.count > 40 ? r.prefix(24) + "…" + r.suffix(12) : r }

    /// Asked on the panel: what goes from a server is gone for good, and the Trash of this Mac is not ours to empty or fill unasked.
    func remove(_ names: [String], on side: FileDesk.Side) {
        guard let desk, let host, !names.isEmpty else { return }
        let what = names.count == 1 ? "“\(Self.short(names[0]))”" : L("\(names.count) items", "\(names.count) mục"), mac = side == .mac
        host.ask(TermQuestion(head: mac ? L("Move to Trash", "Bỏ vào Thùng rác") : L("Delete files", "Xoá file"),
            title: mac ? L("Move \(what) to the Trash?", "Chuyển \(what) vào Thùng rác?") : L("Delete \(what) on \(desk.name)?", "Xoá \(what) trên \(desk.name)?"),
            words: mac ? L("You can take it back from the Trash.", "Có thể lấy lại từ Thùng rác.")
                : L("A server has no Trash: this cannot be undone. A folder goes with all that is in it.", "Server không có thùng rác, xoá rồi không lấy lại được. Thư mục bị xoá cùng mọi thứ bên trong."),
            acts: [.init(name: mac ? L("Move", "Chuyển") : L("Delete", "Xoá")) { [weak host] in desk.remove(side, names) { if let w = $0 { host?.tell(FileDesk.words(w)) } } }],
            stands: { [weak self] in self?.desk === desk }))
    }

    override func layout() {
        super.layout()
        let w = (bounds.width / 2).rounded(), h = bounds.height
        left.frame = NSRect(x: 0, y: 0, width: w, height: h)
        right.frame = NSRect(x: w, y: 0, width: bounds.width - w, height: h)
        line.frame = NSRect(x: w, y: 0, width: 1, height: h)
    }
}

/// A table that opens with Return, and tells when a drag has left.
final class FileTable: NSTableView {
    var onOpen: () -> Void = {}, onUp: () -> Void = {}, onRemove: () -> Void = {}, onLeave: () -> Void = {}, onAcross: () -> Void = {}
    override func keyDown(with e: NSEvent) {
        let m = e.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (e.keyCode, m) {
        case (36, []), (76, []), (125, .command), (124, []): onOpen()
        case (126, .command), (123, []): onUp()
        case (51, .command), (117, []): onRemove()
        case (48, []), (48, .shift): onAcross()
        default: super.keyDown(with: e)
        }
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { super.draggingExited(sender); onLeave() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { super.draggingEnded(sender); onLeave() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FileColumn: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let side: FileDesk.Side
    private let look: FormLook
    private unowned let page: TermFilesView
    let table = FileTable()
    private let icon = NSImageView(), name = NSTextField(labelWithString: ""), spin = NSProgressIndicator(), scroll = NSScrollView()
    private var back: FormButton!, up: FormButton!, again: FormButton!, find: FormButton!, more: FormButton!
    private let crumbs: FileCrumbs, heads: FileHeads, filter = NSTextField(), box: FormBox
    private let note = NSTextField(wrappingLabelWithString: ""), detail = NSTextField(wrappingLabelWithString: ""), landing: FileLanding, job: FileJob
    private var retry: FormButton!, terminal: FormButton!
    private let foot = NSView(), count = NSTextField(labelWithString: "")
    private var across: FormButton!, pen: FormButton!, bin: FormButton!
    private var rows: [FileItem] = [], showing = "", quiet = false
    private var desk: FileDesk? { page.desk }
    private static let kind = NSPasteboard.PasteboardType("local.devbuddy.files")

    init(_ side: FileDesk.Side, _ look: FormLook, _ page: TermFilesView) {
        self.side = side; self.look = look; self.page = page
        crumbs = FileCrumbs(look); heads = FileHeads(look); box = FormBox(filter, look); landing = FileLanding(look); job = FileJob(look)
        super.init(frame: .zero)
        wantsLayer = true
        icon.image = look.icon(side == .mac ? "laptopcomputer" : "server.rack", 13, look.ink); icon.setAccessibilityElement(false)
        name.font = look.font(14, .semibold); name.textColor = look.ink; name.lineBreakMode = .byTruncatingMiddle
        spin.style = .spinning; spin.controlSize = .small; spin.isDisplayedWhenStopped = false
        back = tool("chevron.left", L("Back", "Quay lại")) { [weak self] in guard let self else { return }; self.desk?.goBack(self.side) }
        up = tool("arrow.up", L("The folder above", "Lên một cấp"), keys: "⌘↑") { [weak self] in guard let self else { return }; self.desk?.up(self.side) }
        again = tool("arrow.clockwise", L("Look again", "Tải lại"), .again) { [weak self] in guard let self else { return }; self.desk?.again(self.side) }
        find = tool("magnifyingglass", L("Find in this folder", "Tìm trong thư mục này"), .find) { [weak self] in self?.flipFilter() }
        more = tool("ellipsis", L("More", "Thêm lựa chọn")) { [weak self] in self?.openMore() }
        filter.isBordered = false; filter.drawsBackground = false; filter.focusRingType = .none
        filter.font = look.font(13); filter.textColor = look.ink; filter.delegate = self
        filter.placeholderAttributedString = NSAttributedString(string: L("e.g. log", "VD: log"), attributes: [.font: look.font(13), .foregroundColor: look.quiet])
        filter.setAccessibilityLabel(L("Find in this folder", "Tìm trong thư mục này"))
        box.isHidden = true
        crumbs.onGo = { [weak self] p in guard let self else { return }; self.desk?.go(self.side, p) }
        heads.onSort = { [weak self] s in guard let self else { return }; self.desk?.sort(self.side, s) }
        let c = NSTableColumn(identifier: .init("file")); c.resizingMask = .autoresizingMask
        table.addTableColumn(c); table.headerView = nil; table.style = .plain; table.backgroundColor = .clear; table.gridStyleMask = []
        table.rowHeight = 30; table.intercellSpacing = .zero; table.allowsMultipleSelection = true; table.focusRingType = .none; table.allowsTypeSelect = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self; table.delegate = self
        table.target = self; table.doubleAction = #selector(opened)
        table.registerForDraggedTypes([Self.kind, .fileURL])
        table.setDraggingSourceOperationMask(.copy, forLocal: true); table.setDraggingSourceOperationMask(.copy, forLocal: false)
        table.draggingDestinationFeedbackStyle = .none
        table.setAccessibilityLabel(side == .mac ? L("Files of this Mac", "File trên máy này") : L("Files of the server", "File trên server"))
        table.onOpen = { [weak self] in self?.opened() }
        table.onUp = { [weak self] in guard let self else { return }; self.desk?.up(self.side) }
        table.onRemove = { [weak self] in self?.removePicked() }
        table.onLeave = { [weak self] in self?.landing.show(nil) }
        table.onAcross = { [weak self] in guard let self else { return }; self.window?.makeFirstResponder(self.page.column(self.side.other).table) }
        scroll.documentView = table; scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.scrollerStyle = .overlay; scroll.autohidesScrollers = true
        note.font = look.font(13); note.textColor = look.ink; note.alignment = .center; note.isSelectable = false
        detail.font = .monospacedSystemFont(ofSize: 11, weight: .regular); detail.textColor = look.quiet; detail.alignment = .center; detail.isSelectable = true; detail.maximumNumberOfLines = 4
        retry = FormButton(L("Try again", "Thử lại"), .plain, look) { [weak self] in guard let self else { return }; self.desk?.again(self.side) }
        terminal = FormButton(L("Open a terminal", "Mở terminal"), .primary, look) { [weak self] in if let k = self?.desk?.kind { self?.page.onTerminal(k) } }
        foot.wantsLayer = true; foot.layer?.backgroundColor = look.shade(0.06).cgColor
        count.font = look.font(12.5, .medium); count.textColor = look.ink; count.lineBreakMode = .byTruncatingTail
        across = FormButton(side == .mac ? L("Copy to server", "Chép sang server") : L("Copy to this Mac", "Chép về máy"), .primary, look) { [weak self] in self?.sendAcross() }
        pen = tool("pencil", L("Rename", "Đổi tên")) { [weak self] in guard let self, let n = self.pickedNames.first else { return }; self.name(n) }
        bin = tool("trash", side == .mac ? L("Move to Trash", "Chuyển vào Thùng rác") : L("Delete", "Xoá")) { [weak self] in self?.removePicked() }
        for v in [count, pen, bin, across] as [NSView] { foot.addSubview(v) }
        job.onEnd = { [weak self] c in self?.desk?.forget(c) }
        for v in [icon, name, spin, back, up, again, find, more, crumbs, box, heads, scroll, note, detail, retry, terminal, foot, job, landing] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    private func tool(_ icon: String, _ help: String, _ act: TermAct? = nil, keys: String = "", _ run: @escaping () -> Void) -> FormButton {
        weak var me: NSView?
        let b = FormButton("", .link, look, icon: icon) { if let me { TermMotion.tap(me) }; run() }
        me = b; b.wantsLayer = true
        b.hint(help, act, keys: keys, look); b.setAccessibilityLabel(help)
        return b
    }

    // MARK: Showing

    func refresh() {
        guard let desk else { rows = []; table.reloadData(); return }
        let c = desk[side]
        name.stringValue = side == .mac ? L("This Mac", "Máy này") : desk.name; name.toolTip = name.stringValue
        if c.busy { spin.startAnimation(nil) } else { spin.stopAnimation(nil) }
        back.isHidden = c.back.isEmpty; up.isEnabled = c.path != "/" && !c.path.isEmpty
        crumbs.path = c.path; heads.show(c.sort, down: c.down)
        let place = ObjectIdentifier(desk).debugDescription + c.path
        if rows != c.shown || place != showing {
            let moved = place != showing
            rows = c.shown; showing = place
            quiet = true
            table.reloadData()
            table.selectRowIndexes(IndexSet(rows.indices.filter { c.picked.contains(rows[$0].name) }), byExtendingSelection: false)
            quiet = false
            if moved { table.scroll(.zero); TermMotion.turn(scroll) }
        } else if Set(pickedNames) != c.picked {
            quiet = true
            table.selectRowIndexes(IndexSet(rows.indices.filter { c.picked.contains(rows[$0].name) }), byExtendingSelection: false)
            quiet = false
        }
        if let first = table.selectedRowIndexes.first, !c.busy { table.scrollRowToVisible(first) }
        if box.isHidden != c.filter.isEmpty, box.isHidden || filter.currentEditor() == nil { box.isHidden = c.filter.isEmpty; crumbs.isHidden = !box.isHidden; if box.isHidden { filter.stringValue = "" } }
        // In place of the list: what went wrong, or that there is nothing.
        let lost = c.trouble != nil, had = lost && !scroll.isHidden && window?.firstResponder === table
        scroll.isHidden = lost
        detail.stringValue = ""
        if let t = c.trouble {
            note.stringValue = FileDesk.words(t)
            if case .gone(let w) = t { detail.stringValue = w }
        } else { note.stringValue = c.busy && c.path.isEmpty ? connecting : !c.busy && rows.isEmpty ? (c.filter.isEmpty ? L("Nothing in here.", "Thư mục trống.") : L("Nothing by that name.", "Không có gì tên như vậy.")) : "" }
        note.textColor = lost ? look.ink : look.quiet
        retry.isHidden = !lost
        if case .gone? = c.trouble, side == .server { terminal.isHidden = false } else { terminal.isHidden = true }
        if had { window?.makeFirstResponder(terminal.isHidden ? retry : terminal) }
        job.show(desk.copying(to: side))
        showFoot()
        if typing?.path == true { crumbs.isHidden = true }
        placeName()
        needsLayout = true
    }
    /// The step, the seconds, and after a while what may be holding it up.
    private var connecting: String {
        guard side == .server, let way = desk?.way else { pulse?.invalidate(); pulse = nil; return L("Connecting…", "Đang kết nối…") }
        if pulse == nil {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] t in
                guard let self, self.window != nil, self.desk?.way != nil else { t.invalidate(); self?.pulse = nil; return }
                self.note.stringValue = self.connecting; self.needsLayout = true
            }
            RunLoop.main.add(t, forMode: .common); pulse = t
        }
        let s = ProcessInfo.processInfo.systemUptime - way.began
        return way.step.words(through: way.through) + (s < 1 ? "…" : " · " + TermWaitView.time(Int(s))) + (s < TermConnect.patience ? "" : "\n" + way.step.slow(through: way.through))
    }
    private var pulse: Timer?
    private var pickedNames: [String] { table.selectedRowIndexes.compactMap { rows.indices.contains($0) && rows[$0].usable ? rows[$0].name : nil } }
    private func showFoot() {
        let list = table.selectedRowIndexes.compactMap { rows.indices.contains($0) && rows[$0].usable ? rows[$0] : nil }, was = foot.isHidden
        foot.isHidden = list.isEmpty || desk?[side].trouble != nil
        let bytes = list.filter { !$0.isFolder }.reduce(UInt64(0)) { $0 &+ $1.size }
        count.stringValue = L("\(list.count) picked", "Đã chọn \(list.count)") + (bytes > 0 ? " · " + FileDesk.size(bytes) : "")
        pen.isHidden = list.count != 1
        if was != foot.isHidden { needsLayout = true; if !foot.isHidden { layoutSubtreeIfNeeded(); TermMotion.glide(foot, from: foot.frame.offsetBy(dx: 0, dy: 40), scales: false) } }
        across.dimmed = desk?[side.other].trouble != nil || desk?[side.other].path.isEmpty != false
    }

    // MARK: Doing

    @objc private func opened() {
        let i = table.clickedRow >= 0 && NSApp.currentEvent?.type != .keyDown ? table.clickedRow : table.selectedRow
        if rows.indices.contains(i) { desk?.open(side, rows[i]) }
    }
    private func removePicked() { page.remove(pickedNames, on: side) }
    private func sendAcross() {
        guard let desk, !across.dimmed else { return }
        page.send(pickedNames, from: desk[side].path, to: side.other, into: desk[side.other].path)
    }
    private func openMore() {
        guard let desk else { return }
        TermMenu.open([TermChoiceItem(title: L("New folder", "Thư mục mới"), icon: "folder.badge.plus") { [weak self] in self?.name(nil) },
                       TermChoiceItem(title: L("Go to folder", "Đi tới thư mục"), icon: "arrow.right") { [weak self] in self?.goTo() },
                       TermChoiceItem(title: L("Show hidden files", "Hiện file ẩn"), icon: desk.showsHidden ? "checkmark.square" : "square", apart: true) { desk.showsHidden.toggle() }], under: more, look)
    }

    // MARK: Names, typed in the list itself

    /// What is being typed in the list or in the path. `old`: the one that gets another name; nil: a new folder, on a line of its own at the top.
    private var typing: (field: TermInPlace, old: String?, path: Bool)?
    /// The new folder's line is there.
    private var makes: Bool { typing.map { $0.old == nil && !$0.path && $0.field.superview != nil } ?? false }
    private func begin(_ f: TermInPlace, old: String?, path: Bool = false, in host: NSView, upTo n: Int? = nil) {
        typing?.field.end()
        typing = (f, old, path)
        f.onLate = { [weak self] in self?.page.host?.tell($0) }
        f.onEnd = { [weak self, weak f] held in
            guard let self, self.typing?.field === f else { return }
            self.typing = nil; self.crumbs.isHidden = !self.box.isHidden
            self.needsLayout = true
            if held { self.window?.makeFirstResponder(self.table) }
        }
        host.addSubview(f)
        needsLayout = true; layoutSubtreeIfNeeded(); placeName()
        f.begin(upTo: n)
    }
    func name(_ old: String?) {
        guard let desk, desk[side].trouble == nil, !desk[side].path.isEmpty else { return }
        let s = side, readable = old ?? ""
        let f = TermInPlace(look, readable, says: old == nil ? L("Name of the new folder", "Tên thư mục mới") : L("New name", "Tên mới"), example: old == nil ? L("New folder, e.g. backup", "Thư mục mới, VD: backup") : "", leaves: false) { n in
            n.isEmpty ? L("The name is missing.", "Còn thiếu tên.") : n.utf8.count > 255 ? L("The name is too long.", "Tên quá dài.")
                : FileItem.isName(n) ? nil : L("A name cannot have a slash in it, or be only dots.", "Tên không được có dấu gạch chéo hay chỉ gồm dấu chấm.")
        } keep: { n, then in
            let end: (FileTrouble?) -> Void = { then($0.map(FileDesk.words)) }
            if let old { desk.rename(s, old, n, then: end) } else { desk.makeFolder(s, n, then: end) }
        }
        let stem = (readable as NSString).deletingPathExtension.utf16.count, folder = rows.first { $0.name == old }?.isFolder == true
        begin(f, old: old, in: old == nil ? self : table, upTo: folder ? nil : stem)
    }
    func goTo() {
        guard let desk else { return }
        let s = side
        let f = TermInPlace(look, desk[s].path, says: L("Folder to go to", "Thư mục cần tới"), example: "/var/log", code: true, leaves: false) { p in
            p.isEmpty ? L("The folder is missing.", "Còn thiếu đường dẫn.") : p.utf8.count > 1000 || !TermCommand.isLine(p) ? L("The path is too long.", "Đường dẫn quá dài.") : nil
        } keep: { p, then in
            desk.go(s, s == .mac ? (p as NSString).expandingTildeInPath : p)
            then(nil)
        }
        crumbs.isHidden = true
        begin(f, old: nil, path: true, in: self)
    }
    func stopTyping() { typing?.field.end() }
    /// Over the name it changes, wherever that is by now.
    private func placeName() {
        guard let t = typing else { return }
        if t.path { t.field.frame = NSRect(x: 10, y: 38, width: bounds.width - 20, height: 27) }
        else if let old = t.old {
            guard let i = rows.firstIndex(where: { $0.name == old }) else { return DispatchQueue.main.async { t.field.end() } }
            let r = table.rect(ofRow: i), w = FileGrid.size(r.width)
            t.field.frame = NSRect(x: r.minX + 27, y: r.minY + 1, width: max(120, r.width - 27 - w - (FileGrid.showsDate(r.width) ? FileGrid.date + 8 : 0) - 8), height: r.height - 2)
        } else { t.field.frame = NSRect(x: 35, y: 98, width: bounds.width - 45, height: 28) }
    }
    func flipFilter() {
        if typing?.path == true { typing?.field.end() }
        let open = box.isHidden
        box.isHidden = !open; crumbs.isHidden = open
        if open { window?.makeFirstResponder(filter); box.focused = true } else { filter.stringValue = ""; desk?.filter(side, ""); window?.makeFirstResponder(table) }
    }
    func controlTextDidChange(_ n: Notification) { desk?.filter(side, filter.stringValue) }
    func controlTextDidEndEditing(_ n: Notification) { box.focused = false }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
        if s == #selector(NSResponder.cancelOperation(_:)) { flipFilter(); return true }
        if s == #selector(NSResponder.insertNewline(_:)) || s == #selector(NSResponder.moveDown(_:)) {
            window?.makeFirstResponder(table)
            if table.selectedRow < 0, !rows.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
            return true
        }
        return false
    }

    // MARK: The list

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ t: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { FileRowBack(look) }
    func tableView(_ t: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("row")
        let v = t.makeView(withIdentifier: id, owner: nil) as? FileRow ?? { let v = FileRow(look); v.identifier = id; return v }()
        v.show(rows[row])
        return v
    }
    func tableView(_ t: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? { rows[row].name }
    func tableViewSelectionDidChange(_ n: Notification) {
        guard !quiet, let desk else { return }
        desk[side].picked = Set(pickedNames)
        showFoot()
    }

    // MARK: Dragging

    func tableView(_ t: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard let desk, rows.indices.contains(row), rows[row].usable, desk[side].trouble == nil else { return nil }
        let p = NSPasteboardItem()
        p.setString(rows[row].name, forType: Self.kind)
        if side == .mac { p.setString(URL(fileURLWithPath: SftpLink.join(desk[side].path, rows[row].name)).absoluteString, forType: .fileURL) }
        return p
    }
    /// Names and the folder they are in: from the other column, or from the Finder for the server's.
    private func load(_ i: any NSDraggingInfo) -> [(folder: String, names: [String])]? {
        guard let desk else { return nil }
        if let from = i.draggingSource as? FileTable {
            guard from === page.column(side.other).table else { return nil }
            let names = i.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: Self.kind) }.filter(FileItem.isName) ?? []
            return names.isEmpty ? nil : [(desk[side.other].path, names)]
        }
        guard side == .server, let files = i.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty else { return nil }
        return Dictionary(grouping: files) { $0.deletingLastPathComponent().path }.map { ($0.key, $0.value.map(\.lastPathComponent)) }
    }
    func tableView(_ t: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation op: NSTableView.DropOperation) -> NSDragOperation {
        guard let desk, desk[side].trouble == nil, !desk[side].path.isEmpty, load(info) != nil else { landing.show(nil); return [] }
        let at = t.row(at: t.convert(info.draggingLocation, from: nil)), folder = rows.indices.contains(at) && rows[at].isFolder && rows[at].usable ? at : -1
        t.setDropRow(folder, dropOperation: .on)
        let into = folder >= 0 ? rows[folder].name : desk[side].path == "/" ? "/" : (desk[side].path as NSString).lastPathComponent
        landing.show(into, row: folder >= 0 ? convert(t.rect(ofRow: folder), from: t) : nil)
        return .copy
    }
    func tableView(_ t: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation op: NSTableView.DropOperation) -> Bool {
        landing.show(nil)
        guard let desk, let list = load(info) else { return false }
        let into = rows.indices.contains(row) && rows[row].isFolder ? SftpLink.join(desk[side].path, rows[row].name) : desk[side].path
        for l in list { page.send(l.names, from: l.folder, to: side, into: into) }
        return true
    }

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height
        icon.frame = NSRect(x: 14, y: 10, width: 20, height: 18)
        var x = w - 8
        for b in [more, find, again, up, back] as [FormButton] where !b.isHidden { x -= 28; b.frame = NSRect(x: x, y: 6, width: 28, height: 26) }
        spin.frame = NSRect(x: x - 22, y: 11, width: 16, height: 16)
        name.frame = NSRect(x: 40, y: 10, width: max(0, x - 66), height: 19)
        crumbs.frame = NSRect(x: 8, y: 38, width: w - 16, height: 26)
        box.frame = NSRect(x: 10, y: 35, width: w - 20, height: 34)
        heads.frame = NSRect(x: 8, y: 70, width: w - 16, height: 24)
        let low: CGFloat = foot.isHidden ? 0 : 44, jobs: CGFloat = job.isHidden ? 0 : FileJob.height
        foot.frame = NSRect(x: 0, y: h - low, width: w, height: 44)
        job.frame = NSRect(x: 0, y: h - low - jobs, width: w, height: FileJob.height)
        let top: CGFloat = makes ? 130 : 96, t = NSRect(x: 8, y: top, width: w - 16, height: max(0, h - top - low - jobs))
        if scroll.frame != t { scroll.frame = t }
        table.sizeLastColumnToFit(); placeName()
        landing.frame = NSRect(x: 4, y: 70, width: w - 8, height: max(0, h - 74 - low - jobs))
        let nw = min(340, w - 40), nh = note.sizeThatFits(NSSize(width: nw, height: 200)).height, y = max(110, h * 0.32)
        note.frame = NSRect(x: (w - nw) / 2, y: y, width: nw, height: nh)
        let dh = detail.stringValue.isEmpty ? 0 : detail.sizeThatFits(NSSize(width: nw, height: 80)).height
        detail.frame = NSRect(x: (w - nw) / 2, y: y + nh + 8, width: nw, height: dh)
        let by = y + nh + dh + 24, r = retry.intrinsicContentSize.width, tw = terminal.isHidden ? 0 : terminal.intrinsicContentSize.width + 8
        retry.frame = NSRect(x: (w - r - tw) / 2, y: by, width: r, height: 32); terminal.frame = NSRect(x: retry.frame.maxX + 8, y: by, width: max(0, tw - 8), height: 32)
        let a = across.intrinsicContentSize.width
        across.frame = NSRect(x: w - a - 10, y: 6, width: a, height: 32)
        bin.frame = NSRect(x: across.frame.minX - 38, y: 9, width: 28, height: 26); pen.frame = NSRect(x: bin.frame.minX - 30, y: 9, width: 28, height: 26)
        count.frame = NSRect(x: 16, y: 14, width: max(0, (pen.isHidden ? bin : pen).frame.minX - 22), height: 17)
    }
}

/// Where the list's parts stand: the name takes what is left.
private enum FileGrid {
    static let date: CGFloat = 112
    static func size(_ w: CGFloat) -> CGFloat { w >= 230 ? 74 : 0 }
    static func showsDate(_ w: CGFloat) -> Bool { w >= 340 }
}

final class FileRowBack: NSTableRowView {
    private let look: FormLook
    init(_ look: FormLook) { self.look = look; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override var isEmphasized: Bool { get { false } set {} }
    override func drawBackground(in dirtyRect: NSRect) {}
    override func drawSelection(in dirtyRect: NSRect) {
        let r = min(look.small, 7)
        look.shade(superview.map { window?.firstResponder === $0 } == true ? 0.18 : 0.11).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: r, yRadius: r).fill()
    }
}

final class FileRow: NSView {
    private let look: FormLook
    private var item = FileItem(name: "")
    private static let dates: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("ddMMyyyyHHmm"); return f }()
    init(_ look: FormLook) { self.look = look; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    func show(_ i: FileItem) {
        item = i
        let n = FileItem.readable(i.name), bits = "rwxrwxrwx".enumerated().map { i.mode >> (8 - $0.offset) & 1 == 1 ? String($0.element) : "-" }.joined()
        toolTip = [n, i.modified.map(Self.dates.string(from:)) ?? "", bits + (i.isLink ? "  " + L("link", "liên kết") : ""), i.usable ? "" : L("This name cannot be used here.", "Tên này không dùng được ở đây.")].filter { !$0.isEmpty }.joined(separator: "\n")
        setAccessibilityElement(true); setAccessibilityRole(.staticText)
        setAccessibilityLabel(n + ", " + (i.isFolder ? L("folder", "thư mục") : FileDesk.size(i.size)))
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        let w = bounds.width, h = bounds.height
        if let i = look.icon(item.isFolder ? "folder.fill" : "doc", 12.5, item.isFolder ? look.ink : look.quiet) { i.draw(in: NSRect(x: 8 + (18 - i.size.width) / 2, y: (h - i.size.height) / 2, width: i.size.width, height: i.size.height), from: .zero, operation: .sourceOver, fraction: item.usable ? 1 : 0.5, respectFlipped: true, hints: nil) }
        func put(_ s: String, _ r: NSRect, _ c: NSColor, _ size: CGFloat, right: Bool = false) {
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingMiddle; p.alignment = right ? .right : .left
            let t = NSAttributedString(string: s, attributes: [.font: right ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular) : look.font(size), .foregroundColor: c, .paragraphStyle: p]), th = t.size().height
            t.draw(in: NSRect(x: r.minX, y: ((h - th) / 2).rounded(), width: r.width, height: th))
        }
        let wide = FileGrid.size(w)
        var x = w - 8 - wide
        if wide > 0 { put(item.isFolder ? "" : FileDesk.size(item.size), NSRect(x: x, y: 0, width: wide, height: h), look.quiet, 12, right: true) }
        if FileGrid.showsDate(w) { x -= FileGrid.date + 8; if let d = item.modified { put(Self.day(d), NSRect(x: x, y: 0, width: FileGrid.date, height: h), look.quiet, 12, right: true) } }
        put(FileItem.readable(item.name) + (item.isLink ? "  ↪" : ""), NSRect(x: 34, y: 0, width: max(0, x - 42), height: h), item.usable ? look.ink : look.quiet, 13)
    }
    private static let time: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }(), near: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd/MM HH:mm"; return f }(), far: DateFormatter = { let f = DateFormatter(); f.dateFormat = "dd/MM/yyyy"; return f }()
    static func day(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return L("today ", "hôm nay ") + time.string(from: d) }
        return abs(d.timeIntervalSinceNow) < 180 * 86400 ? near.string(from: d) : far.string(from: d)
    }
}

/// The names over the columns; a click sorts by one, another turns it round.
final class FileHeads: NSView {
    var onSort: (FileDesk.Sort) -> Void = { _ in }
    private var buttons: [(FileDesk.Sort, FileHead)] = []
    private let line = NSView()
    init(_ look: FormLook) {
        super.init(frame: .zero)
        buttons = [(.name, L("Name", "Tên")), (.date, L("Changed", "Ngày sửa")), (.size, L("Size", "Dung lượng"))].map { s, n in (s, FileHead(n, right: s != .name, look) { [weak self] in self?.onSort(s) }) }
        line.wantsLayer = true; line.layer?.backgroundColor = look.shade(0.1).cgColor
        for v in buttons.map(\.1) + [line] as [NSView] { addSubview(v) }
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    func show(_ s: FileDesk.Sort, down: Bool) { for (k, b) in buttons { b.down = k == s ? down : nil } }
    override func layout() {
        super.layout()
        let w = bounds.width
        line.frame = NSRect(x: 0, y: bounds.height - 1, width: w, height: 1)
        let wide = FileGrid.size(w)
        var x = w - 8 - wide
        buttons[2].1.isHidden = wide == 0
        buttons[2].1.frame = NSRect(x: x, y: 0, width: wide + 8, height: 22)
        buttons[1].1.isHidden = !FileGrid.showsDate(w)
        if FileGrid.showsDate(w) { x -= FileGrid.date + 8; buttons[1].1.frame = NSRect(x: x, y: 0, width: FileGrid.date + 8, height: 22) }
        buttons[0].1.frame = NSRect(x: 26, y: 0, width: max(0, min(120, x - 34)), height: 22)
    }
}
final class FileHead: NSButton {
    private let look: FormLook, right: Bool, run: () -> Void
    /// nil: the list goes by something else.
    var down: Bool? { didSet { needsDisplay = true; setAccessibilityValue(down.map { $0 ? L("largest first", "giảm dần") : L("smallest first", "tăng dần") }) } }
    init(_ title: String, right: Bool, _ look: FormLook, run: @escaping () -> Void) {
        self.look = look; self.right = right; self.run = run
        super.init(frame: .zero)
        self.title = title; isBordered = false; focusRingType = .none; target = self; action = #selector(pressed)
        setAccessibilityLabel(L("Sort by \(title)", "Xếp theo \(title)"))
    }
    required init?(coder: NSCoder) { nil }
    @objc private func pressed() { run() }
    override func draw(_ dirtyRect: NSRect) {
        let t = NSAttributedString(string: title + (down.map { $0 ? " ↓" : " ↑" } ?? ""), attributes: [.font: look.font(11.5, down == nil ? .regular : .semibold), .foregroundColor: down == nil ? look.quiet : look.ink]), s = t.size()
        t.draw(at: NSPoint(x: right ? bounds.width - 8 - s.width : 8, y: ((bounds.height - s.height) / 2).rounded()))
        if window?.firstResponder === self { look.accent.setStroke(); let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4); p.lineWidth = 2; p.stroke() }
    }
}

/// The way to the folder: every step can be pressed. What does not fit is behind "…".
final class FileCrumbs: NSView {
    var onGo: (String) -> Void = { _ in }
    var path = "" { didSet { if path != oldValue { fill() } } }
    private let look: FormLook
    private var steps: [(FormButton, NSTextField?)] = []
    private var dots: FormButton!
    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        dots = FormButton("…", .link, look) { [weak self] in
            guard let self else { return }
            let all = self.places, hidden = all.prefix(all.count - self.steps.filter { !$0.0.isHidden }.count)
            TermMenu.open(hidden.reversed().map { p in TermChoiceItem(title: p.name, icon: "folder") { [weak self] in self?.onGo(p.path) } }, under: self.dots, width: 220, look)
        }
        dots.setAccessibilityLabel(L("Folders above", "Các thư mục bên trên"))
        addSubview(dots)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    private var places: [(name: String, path: String)] {
        guard path.hasPrefix("/") else { return [] }
        var out = [(name: "/", path: "/")], at = ""
        for s in path.split(separator: "/") { at += "/" + s; out.append((FileItem.readable(String(s)), at)) }
        return out
    }
    private func fill() {
        for (b, t) in steps { b.removeFromSuperview(); t?.removeFromSuperview() }
        let all = places
        steps = all.enumerated().map { i, p in
            let name = p.name.count > 28 ? p.name.prefix(16) + "…" + p.name.suffix(10) : p.name
            let b = FormButton(name, .link, look) { [weak self] in self?.onGo(p.path) }
            b.hint(FileItem.readable(p.path), look)
            addSubview(b)
            guard i > 1 else { return (b, nil) }
            let t = NSTextField(labelWithString: "/"); t.font = look.font(12); t.textColor = look.quiet; t.setAccessibilityElement(false); addSubview(t)
            return (b, t)
        }
        needsLayout = true
    }
    override func layout() {
        super.layout()
        // From the end back, as many as there is room for; the last one always.
        let wide = steps.map { $0.0.intrinsicContentSize.width + ($0.1 == nil ? 0 : 6) }
        var room = bounds.width, from = steps.count
        while from > 0, wide[from - 1] <= room - (from > 1 ? 28 : 0) || from == steps.count { from -= 1; room -= wide[from] }
        dots.isHidden = from == 0
        dots.frame = NSRect(x: 0, y: 1, width: 26, height: 24)
        var x: CGFloat = from == 0 ? 0 : 28
        for (i, (b, t)) in steps.enumerated() {
            b.isHidden = i < from; t?.isHidden = i < from
            guard i >= from else { continue }
            if let t { t.frame = NSRect(x: x, y: 5, width: 8, height: 16); x += 6 }
            b.frame = NSRect(x: x, y: 1, width: min(b.intrinsicContentSize.width, bounds.width - x), height: 24); x = b.frame.maxX
        }
    }
}

/// The side that would get what is held: lit in the theme's accent, with the folder's name.
final class FileLanding: NSView {
    private let look: FormLook
    private var name: String?, row: NSRect?
    init(_ look: FormLook) { self.look = look; super.init(frame: .zero); wantsLayer = true; isHidden = true }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    /// `row`: a folder in the list, in the column's own measure.
    func show(_ name: String?, row: NSRect? = nil) {
        guard name != self.name || row != self.row else { return }
        let came = self.name == nil && name != nil
        self.name = name; self.row = row
        isHidden = name == nil; needsDisplay = true
        if came { TermMotion.glide(self, from: nil) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let name else { return }
        let r = min(look.small, 8)
        func box(_ b: NSRect, _ fill: CGFloat) { let p = NSBezierPath(roundedRect: b.insetBy(dx: 1, dy: 1), xRadius: r, yRadius: r); look.accent.withAlphaComponent(fill).setFill(); p.fill(); look.accent.setStroke(); p.lineWidth = 2; p.stroke() }
        if let row { box(row.offsetBy(dx: -frame.minX, dy: -frame.minY), 0.22) } else { box(bounds, 0.16) }
        let t = NSAttributedString(string: L("Copy into “\(TermFilesView.short(name))”", "Chép vào “\(TermFilesView.short(name))”"), attributes: [.font: look.font(13, .semibold), .foregroundColor: look.onAccent]), s = t.size()
        let chip = NSRect(x: ((bounds.width - s.width) / 2 - 14).rounded(), y: bounds.height - 48, width: s.width + 28, height: 32)
        look.accent.setFill(); NSBezierPath(roundedRect: chip, xRadius: min(look.small, 16), yRadius: min(look.small, 16)).fill()
        t.draw(at: NSPoint(x: chip.minX + 14, y: chip.midY - s.height / 2))
    }
}

/// A copy, in the column that gets it: something turns at once; when it takes longer, how far it is and how long it will be.
final class FileJob: NSView {
    static let height: CGFloat = 54
    var onEnd: (FileCopy) -> Void = { _ in }
    private let look: FormLook, spin = NSProgressIndicator(), icon = NSImageView(), title = NSTextField(labelWithString: ""), under = NSTextField(labelWithString: "")
    private let track = NSView(), bar = NSView()
    private var end: FormButton!, copy: FileCopy?, waiting = 0, began = Date(), timer: Timer?, part: CGFloat?

    init(_ look: FormLook) {
        self.look = look
        super.init(frame: .zero)
        wantsLayer = true; layer?.backgroundColor = look.shade(0.09).cgColor; layer?.masksToBounds = true
        isHidden = true
        spin.style = .spinning; spin.controlSize = .small; spin.isDisplayedWhenStopped = false
        title.font = look.font(12.5, .medium); title.textColor = look.ink; title.lineBreakMode = .byTruncatingMiddle
        under.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular); under.textColor = look.quiet; under.lineBreakMode = .byTruncatingTail
        track.wantsLayer = true; track.layer?.backgroundColor = look.shade(0.2).cgColor
        bar.wantsLayer = true; bar.layer?.backgroundColor = look.accent.cgColor; bar.layer?.anchorPoint = .zero
        end = FormButton("", .link, look, icon: "xmark") { [weak self] in if let c = self?.copy { self?.onEnd(c) } }
        for v in [track, bar, spin, icon, title, under, end] as [NSView] { addSubview(v) }
        setAccessibilityElement(true); setAccessibilityRole(.progressIndicator)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }

    func show(_ c: (now: FileCopy, waiting: Int)?) {
        if c?.now !== copy { began = Date(); part = nil }
        let came = copy == nil && c != nil
        copy = c?.now; waiting = c?.waiting ?? 0
        isHidden = copy == nil
        if came { superview?.layoutSubtreeIfNeeded(); TermMotion.glide(self, from: frame.offsetBy(dx: 0, dy: 30), scales: false) }
        say()
        let busy = copy.map { !$0.now.finished } ?? false
        if busy, timer == nil {
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.say() } }
            RunLoop.main.add(t, forMode: .common); timer = t
        } else if !busy { timer?.invalidate(); timer = nil }
    }
    override func viewWillMove(toWindow w: NSWindow?) { super.viewWillMove(toWindow: w); if w == nil { timer?.invalidate(); timer = nil } }

    private func say() {
        guard let copy else { spin.stopAnimation(nil); return }
        let s = copy.now, help = s.finished ? L("Close", "Đóng") : L("Stop", "Dừng")
        end.hint(help, look); end.setAccessibilityLabel(help)
        icon.isHidden = !s.finished
        if s.finished {
            spin.stopAnimation(nil)
            let bad = s.failed > 0
            icon.image = look.icon(bad ? "exclamationmark.triangle" : "checkmark.circle", 13, bad ? look.warn : look.ink)
            title.stringValue = s.why == .stopped ? L("Stopped after \(s.files) files", "Đã dừng sau \(s.files) file") : L("\(s.files) files copied", "Đã chép \(s.files) file") + (s.bytes > 0 ? " · " + FileDesk.size(s.bytes) : "")
            var more: [String] = []
            if bad, s.why != .stopped, let w = s.why { more.append((s.failed > 1 ? L("\(s.failed) not copied. ", "\(s.failed) mục chưa chép được. ") : L("Not all of it. ", "Chưa xong hết. ")) + FileDesk.words(w)) }
            if s.skipped > 0 { more.append(L("\(s.skipped) links or odd files left out", "Bỏ qua \(s.skipped) liên kết hoặc file lạ")) }
            under.stringValue = more.joined(separator: " · ")
        } else {
            spin.startAnimation(nil)
            title.stringValue = s.counting ? L("Getting ready…", "Đang chuẩn bị…") : s.allFiles > 1 ? L("Copying \(min(s.files + 1, s.allFiles)) of \(s.allFiles) · ", "Đang chép \(min(s.files + 1, s.allFiles))/\(s.allFiles) · ") + FileItem.readable(s.name) : L("Copying ", "Đang chép ") + FileItem.readable(s.name)
            // Short ones come and go with only the turning sign.
            let long = Date().timeIntervalSince(began) > 1 && !s.counting
            var bits: [String] = []
            if long {
                if let l = s.left { bits.append(L("\(FileDesk.time(l)) left", "còn \(FileDesk.time(l))")) }
                bits.append(L("\(FileDesk.size(s.bytes)) of \(FileDesk.size(s.all))", "\(FileDesk.size(s.bytes)) / \(FileDesk.size(s.all))"))
                if s.speed > 0 { bits.append(FileDesk.size(UInt64(s.speed)) + "/s") }
            }
            if waiting > 0 { bits.append(L("\(waiting) more waiting", "\(waiting) lượt đang chờ")) }
            under.stringValue = bits.joined(separator: " · ")
            part = long && s.all > 0 ? min(1, CGFloat(Double(s.bytes) / Double(s.all))) : nil
        }
        title.toolTip = title.stringValue; under.toolTip = under.stringValue
        setAccessibilityLabel(title.stringValue + ". " + under.stringValue); setAccessibilityValue(part.map { Int($0 * 100) })
        track.isHidden = part == nil || s.finished; bar.isHidden = track.isHidden
        place()
    }
    private func place() {
        let w = bounds.width, two = !under.stringValue.isEmpty
        spin.frame = NSRect(x: 16, y: (bounds.height - 16) / 2, width: 16, height: 16); icon.frame = spin.frame.insetBy(dx: -1, dy: -1)
        end.frame = NSRect(x: w - 36, y: (bounds.height - 26) / 2, width: 28, height: 26)
        title.frame = NSRect(x: 42, y: two ? 9 : 18, width: max(0, w - 86), height: 17)
        under.frame = NSRect(x: 42, y: 28, width: max(0, w - 86), height: 16)
        track.frame = NSRect(x: 0, y: 0, width: w, height: 3)
        // It only ever stretches, so it moves without anything being laid out.
        CATransaction.begin(); CATransaction.setAnimationDuration(TermMotion.isOff ? 0 : 0.2); CATransaction.setDisableActions(TermMotion.isOff)
        bar.frame = NSRect(x: 0, y: 0, width: w, height: 3)
        bar.layer?.setAffineTransform(CGAffineTransform(scaleX: max(0.0001, part ?? 0), y: 1))
        CATransaction.commit()
    }
    override func layout() { super.layout(); place() }
}
