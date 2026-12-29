import AppKit

// The terminal's window, never put on the screen: who gets what is typed, and what the buttons say. Servers are made up, and in place of
// ssh is a small program that says back what it was sent. The clipboard is not touched.

@MainActor func begin() {
    var ran = 0, failed = 0
    func check(_ ok: Bool, _ what: @autoclosure () -> String, line: Int = #line) { ran += 1; if !ok { failed += 1; print("FAIL line \(line): \(what())") } }
    func all<T: NSView>(_ v: NSView, _: T.Type) -> [T] { v.subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + all($0, T.self) } }

    let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("term-window-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let ssh = home.appendingPathComponent("ssh")
    try! "#!/bin/sh\nstty raw -echo\nprintf ready\nexec cat -v -t -u\n".write(to: ssh, atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ssh.path)
    TermWindow.folder = { home }; TermWindow.hosts = { [] }; TermWindow.ssh = ssh.path
    Lang.override = .en
    let store = TermStore(folder: home), servers = ["a", "b", "c"].map { TermServer(id: $0, name: "Server \($0)", address: "203.0.113.10", user: "demo") }
    servers.forEach { try! store.put($0) }
    try! store.put(TermCommand(name: "Uptime", text: "uptime", group: "Machine"))
    let group = TermGroup(name: "Shop", places: servers.map { "saved:" + $0.id }); try! store.put(group)

    let w = TermWindow(); w.newPage(); w.contentView!.layoutSubtreeIfNeeded()
    func rows(_ v: NSView) -> [TermStartRow] { all(v, TermStartRow.self) }
    func text(_ s: TermSession) -> String { s.with { c in
        let cells = UnsafeMutablePointer<TermCell>.allocate(capacity: c.cols); defer { cells.deallocate() }
        var wraps = false, out = ""
        for r in c.firstRow..<(c.screenTop + c.rows) where c.read(row: r, into: cells, wraps: &wraps) { for i in 0..<c.cols where cells[i].flags & TermFlag.tail == 0 { if cells[i].ch != 0, let u = Unicode.Scalar(cells[i].ch) { out.unicodeScalars.append(u) } } }
        return out.replacingOccurrences(of: " ", with: "")
    } }
    func wait(_ ok: () -> Bool) { let end = Date().addingTimeInterval(5); while !ok(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
    /// Has just come to these screens, and to no other.
    var seen: [ObjectIdentifier: String] = [:]
    func came(_ words: String, to list: [TermSession], _ what: String, line: Int = #line) {
        let every = w.space!.panes
        func new(_ s: TermSession) -> String { String(text(s).dropFirst(seen[ObjectIdentifier(s)]?.count ?? 0)) }
        wait { list.allSatisfy { new($0).count >= words.count } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        for s in every { let n = new(s), want = list.contains { $0 === s } ? words : ""; check(n == want, "\(what): \(TermWindow.name(s)) got “\(n)”, not “\(want)”", line: line) }
        for s in every { seen[ObjectIdentifier(s)] = text(s) }
    }
    func press(_ c: String, _ code: UInt16, _ m: NSEvent.ModifierFlags = [], plain: String? = nil) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: 0, context: nil, characters: c, charactersIgnoringModifiers: plain ?? c, isARepeat: false, keyCode: code)!
    }

    // One screen or none: the key says why, and turns nothing on.
    func bubbles() -> [TermBubble] { w.contentView!.subviews.compactMap { $0 as? TermBubble } }
    check(w.performKeyEquivalent(with: press("b", 11, .command)) && bubbles().count == 1 && !w.space!.together, "no screens: a line, nothing on")

    rows(w.start).first { if case .group = $0.goal { true } else { false } }!.onPress([])
    let t = w.space!, s = t.panes
    check(s.count == 3 && !t.together && t.reach == 0, "a group opens with typing in all off")
    wait { s.allSatisfy { text($0) == "ready" } }
    for x in s { seen[ObjectIdentifier(x)] = text(x) }
    func strip() -> TermChoice { all(w.strip, TermChoice.self)[0] }
    func cards() -> [String] { all(w.contentView!, TermCard.self).flatMap { c in all(c, FormButton.self).map(\.title) } }
    let term = { w.term! }

    term().insertText("a", replacementRange: NSRange(location: NSNotFound, length: 0)); came("a", to: [s[0]], "off: only the one in front")
    check(strip().title == "Type in all", "its name")
    check(w.performKeyEquivalent(with: press("b", 11, .command)) && t.together && t.reach == 3 && strip().on && strip().title == "Typing in 3 screens", "Cmd-B turns it on, and it says how many")
    check(w.stage.panes.allSatisfy { ($0.accessibilityLabel() ?? "").contains("gets what you type") }, "each says that it gets it")
    check(w.performKeyEquivalent(with: press("b", 11, .command)) && !t.together && !strip().on, "once more turns it off")
    check(w.performKeyEquivalent(with: press("I", 34, [.command, .shift])) && t.together, "the second way")

    let none = NSRange(location: NSNotFound, length: 0)
    term().insertText("ls", replacementRange: none); came("ls", to: s, "letters")
    // Vietnamese: letters taken back and put again, and letters held until they are done.
    term().insertText("ê", replacementRange: NSRange(location: 2, length: 1)); came("^?ê", to: s, "a letter changed after it was typed")
    term().setMarkedText("vie", selectedRange: none, replacementRange: none); came("", to: [], "nothing until the word is done")
    term().insertText("e", replacementRange: none); came("e", to: s, "the word when it is done")
    term().paste(words: "x\ny"); came("x^My", to: s, "paste")
    for (e, says, what) in [(press("\r", 36), "^M", "Return"), (press("\u{3}", 8, .control, plain: "c"), "^C", "Ctrl-C"), (press("\u{F700}", 126), "^[[A", "an arrow"), (press("\u{7f}", 51), "^?", "Delete"), (press("\t", 48), "^I", "Tab")] {
        term().keyDown(with: e); came(says, to: s, what)
    }
    let b = press("\u{2}", 11, .control, plain: "b")
    check(!w.performKeyEquivalent(with: b) && t.together, "Ctrl-B is not ours"); term().keyDown(with: b); came("^B", to: s, "Ctrl-B is the program's")
    w.use(TermCommand(text: "uptime")); came("uptime", to: s, "Paste on a card")
    w.use(TermCommand(text: "uptime"), runs: true); came("^Uuptime^M", to: s, "Run on a card")

    // What a card says before the click.
    for (n, run, tip) in [(0, "Run", "Runs it in the terminal now"), (1, "Run", "Runs it in the terminal now"), (3, "Run in 3 screens", "Runs it in all 3 screens now")] {
        let f = TermCardActs().face(TermCommand(text: "uptime"), name: "Uptime", mine: true, types: true, screens: n)
        check(f.acts[0].name == run && f.acts[0].says == tip && f.acts[1].name == "Paste", "the card, \(n) screens")
    }

    // One whose program has ended is left out, though it is the one in front.
    s[0].pty?.hangUpNow()
    wait { s[0].ended != nil }
    check(s[0].ended != nil, "its program is gone")
    do {
        w.refresh()
        check(t.reach == 2 && t.typists.map(ObjectIdentifier.init) == [s[1], s[2]].map(ObjectIdentifier.init) && strip().title == "Typing in 2 screens", "an ended one does not count")
        for x in s { seen[ObjectIdentifier(x)] = text(x) }
        term().insertText("k", replacementRange: none); came("k", to: [s[1], s[2]], "and gets nothing")
    }
    // Another screen: off, and it is said.
    check(t.together, "still on"); w.open([.saved(servers[1])])
    check(w.space!.panes.count == 4 && !w.space!.together && bubbles().contains { _ in true }, "a new screen turns it off")
    t.together = true; w.stage.panes.first { $0.session === s[0] }?.onAgain()
    check(!t.together, "so does starting one again")
    t.together = true; w.newPage(); check(!w.space!.together, "a new tab has it off"); w.pick(0); check(w.space!.together, "each tab has its own")
    t.together = false

    // Resting on a button brings its tip, whole and inside the window, and leaving takes it away.
    let split = all(w.strip, FormButton.self).first { TermHint.of($0)?.act == .splitChoose }!, h = TermHint.of(split)!
    TermHintBoard.shared.wait(h, on: split); check(bubbles().isEmpty, "not at once")
    wait { !bubbles().isEmpty }
    let at = w.contentView!.convert(split.bounds, from: split)
    check(bubbles().count == 1 && w.contentView!.bounds.contains(bubbles()[0].frame) && abs(bubbles()[0].frame.minY - at.maxY - 6) < 2, "the tip is under its button: \(bubbles().map(\.frame)) \(at)")
    TermHintBoard.shared.leave(h); check(bubbles().isEmpty, "and goes")

    // The tips. Every button of an icon only says what it is; those with a key show the one of the list.
    var acts: [TermAct: Set<String>] = [:]
    func look(_ when: String) {
        w.contentView!.layoutSubtreeIfNeeded()
        func each(_ v: NSView) {
            if let h = TermHint.of(v), let a = h.act { acts[a, default: []].insert(h.keys) }
            if let b = v as? FormButton, !b.isHiddenOrHasHiddenAncestor { check(b.toolTip == nil && (!b.title.isEmpty || b.image == nil || !(TermHint.of(b)?.name ?? "").isEmpty), "\(when): a button with no words says nothing: \(type(of: b.superview!)) \(b.isHidden) \(b.frame)") }
            v.subviews.forEach(each)
        }
        each(w.contentView!)
    }
    look("several screens"); w.run(.find); look("find"); w.run(.commands); look("panel"); w.run(.settings); look("settings")
    let tab = all(w.strip, TermTab.self)
    check(TermHint.of(tab[0])?.keys == "⌘1" && TermHint.of(tab[1])?.keys == "⌘2", "a tab says its number")
    check(all(tab[0], FormButton.self).allSatisfy { TermHint.of($0)?.keys == "" }, "Cmd-W closes the screen there, not the tab")
    w.pick(1); w.contentView!.layoutSubtreeIfNeeded(); check(all(all(w.strip, TermTab.self)[1], FormButton.self).allSatisfy { TermHint.of($0)?.act == .close }, "here it closes the tab")
    look("Station"); w.openFiles(.saved(servers[2])); look("files")
    let expected: Set<TermAct> = [.newTab, .close, .splitChoose, .big, .together, .commands, .log, .find, .next, .previous, .again, .side, .settings, .keys]
    check(Set(acts.keys) == expected, "buttons with a key: \(expected.symmetricDifference(acts.keys))")
    for (a, k) in acts { check(k == [TermKeys.label(a)], "\(a): \(k)") }
    check((0..<12).map { TermKeys.tab($0, of: 12) } == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6", "⌘7", "⌘8", "", "", "", "⌘9"], "nine keys for tabs, the last one is the last tab")

    // Where a tip goes: in the window whole, under its button or over it.
    let room = NSRect(x: 0, y: 0, width: 560, height: 320), size = NSSize(width: 200, height: 30)
    for flipped in [true, false] { for x in stride(from: 0.0, through: 530, by: 53) { for y in [0.0, 6, 150, 292] {
        let by = NSRect(x: x, y: y, width: 30, height: 28), r = TermHintBoard.spot(size, by: by, in: room, flipped: flipped)
        check(room.contains(r) && !r.intersects(by), "in sight: \(r) by \(by)")
    } } }

    // Suggested names in the forms. The model is a made-up one: nothing is sent.
    let mode = UserDefaults.standard.string(forKey: TermNamingMode.key); defer { UserDefaults.standard.set(mode, forKey: TermNamingMode.key) }
    let paper = TermTheme.paper.look(TermWindow.appLook())
    var holders: [NSWindow] = []
    /// In a window of its own that is never shown, as wide as the panel usually is.
    func hold<F: TermForm>(_ f: F, _ size: NSSize = NSSize(width: 288, height: 560)) -> F {
        let h = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: true); h.isReleasedWhenClosed = false
        f.frame = NSRect(origin: .zero, size: size); h.contentView = f; holders.append(h); f.layoutSubtreeIfNeeded()
        return f
    }
    func box(_ f: TermForm, _ says: String) -> TermField { f.fields.first { $0.input.accessibilityLabel() == says }! }
    func field(_ f: TermForm, _ says: String) -> NSTextField { box(f, says).input }
    func put(_ f: TermForm, _ says: String, _ words: String) { let t = field(f, says); t.stringValue = words; f.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: t)) }
    /// What an empty name's field shows: a name on offer, or the example.
    func stands(_ f: TermForm) -> String { box(f, "Name").stand ?? "e.g." }
    func chips(_ f: TermForm) -> [TermNameLine] { f.layoutSubtreeIfNeeded(); return all(f, TermNameLine.self).filter { !$0.isHidden } }
    let has = [("docker logs -f api", "Log api"), ("docker logs -f worker", "Log worker")].map { TermCommand(name: $0.1, text: $0.0, group: "Docker") }
    var kept: TermCommand?
    func form(_ c: TermCommand, new: Bool = true) -> TermCommandForm { kept = nil; return hold(TermCommandForm(paper, c, new: new, groups: ["Docker"], all: has) { kept = $0; return nil }) }

    TermNamingMode.offline.save()
    var asked: [String] = []; TermNamer.ask = { _, _, q in asked.append(q); return "never" }; TermNamer.rest = .milliseconds(20)
    var f = form(TermCommand(text: "docker logs -f web", group: "Docker"))
    let low = f.save.convert(NSPoint.zero, to: nil).y
    check(stands(f) == "Log web" && field(f, "Name").stringValue.isEmpty && chips(f).count == 2, "the best stands there, two under it: \(stands(f)) \(chips(f).map(\.name))")
    f.go(); check(kept?.name == "Log web", "Save takes it untouched")
    f = form(TermCommand(text: "docker logs -f web", group: "Docker")); put(f, "Name", "Mine"); f.go()
    check(kept?.name == "Mine" && chips(f).isEmpty, "what is typed is kept, and no more is offered")
    f = form(TermCommand(text: "docker logs -f web", group: "Docker")); let second = chips(f)[0].name; chips(f)[0].performClick(nil)
    check(field(f, "Name").stringValue == second && chips(f).map(\.name).contains("Log web"), "a click takes one, and the first can be had back")
    f.go(); check(kept?.name == second, "and it is kept")
    f = form(TermCommand()); check(chips(f).isEmpty && stands(f).hasPrefix("e.g."), "nothing yet: the example")
    put(f, "Command", "docker logs -f web"); put(f, "Group", "Docker")
    f.layoutSubtreeIfNeeded(); check(stands(f) == "Log web" && f.save.convert(NSPoint.zero, to: nil).y == low, "names come and nothing moves")
    put(f, "Command", "foo --bar"); check(stands(f) == "foo bar" && chips(f).isEmpty, "one no rule knows gets a plain name"); f.go(); check(kept?.name == "foo bar", "and is kept with it")
    f = form(TermCommand(name: "Old", text: "docker logs -f web", group: "Docker"), new: false); check(field(f, "Name").stringValue == "Old" && chips(f).isEmpty, "a name that is there is left"); f.go(); check(kept?.name == "Old", "and kept")
    f = form(TermCommand(text: "ffmpeg -i in.mov out.mp4")); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); check(asked.isEmpty, "offline asks nobody")

    TermNamingMode.haiku.save()
    var answers: [CheckedContinuation<String?, Never>] = []
    TermNamer.ask = { m, _, q in asked.append(q); check(m == TermNamingMode.saved(), "the one that was picked is asked"); return await withCheckedContinuation { answers.append($0) } }
    func rest() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    f = form(TermCommand(text: "docker logs -f web", group: "Docker")); rest(); check(asked.isEmpty, "the rules are sure: it is not asked")
    f = form(TermCommand()); for t in ["f", "ffm", "ffmpeg -i a", "ffmpeg -i in.mov out.mp4"] { put(f, "Command", t) }
    wait { !answers.isEmpty }; rest()
    check(asked.count == 1 && asked[0].hasSuffix("ffmpeg -i in.mov out.mp4 =>"), "one question, once the typing rests: \(asked)")
    answers.removeFirst().resume(returning: "1. Convert video\n2. Video to MP4\n3. MOV into MP4"); wait { stands(f) == "Convert video" }
    check(stands(f) == "Convert video" && chips(f).map(\.name) == ["Video to MP4", "MOV into MP4"], "its names come in: \(stands(f))")
    chips(f)[0].performClick(nil); check(chips(f).map(\.name) == ["Convert video", "MOV into MP4"], "taking one keeps the others"); f.go(); check(kept?.name == "Video to MP4", "and it is kept")
    f = form(TermCommand(text: "ffmpeg -i in.mov out.mp4")); wait { stands(f) == "Convert video" }; check(asked.count == 1 && stands(f) == "Convert video", "the same is not asked twice")
    // A late answer.
    f = form(TermCommand(text: "ffmpeg -i b.mov b.mp4")); wait { !answers.isEmpty }; put(f, "Name", "Mine")
    answers.removeFirst().resume(returning: "Late"); rest(); check(field(f, "Name").stringValue == "Mine" && chips(f).isEmpty, "late: what was typed stands"); f.go(); check(kept?.name == "Mine", "and is kept")
    f = form(TermCommand(text: "ffmpeg -i c.mov c.mp4")); wait { !answers.isEmpty }; put(f, "Command", "docker ps")
    answers.removeFirst().resume(returning: "Old one"); rest(); check(stands(f) != "Old one", "late for another command: not used")
    // Broken, or none.
    f = form(TermCommand(text: "cd /srv/shop && ffmpeg -i d.mov d.mp4")); wait { !answers.isEmpty }; let own = stands(f); answers.removeFirst().resume(returning: nil); rest(); check(stands(f) == own, "no answer: as it was")
    // Never asked: a secret, a server.
    let before = asked.count
    for t in ["export API_TOKEN=abcd1234abcd1234abcd", "rsync x deploy@203.0.113.10:/srv"] { f = form(TermCommand(text: t)); rest() }
    let sv = hold(TermServerForm(paper, TermServer(address: "api.shop.example", user: "deploy"), new: true, others: servers) { _ in nil }); rest()
    check(stands(sv) == "API shop" && asked.count == before && answers.isEmpty, "a secret and a server are never told: \(stands(sv))")
    TermNamingMode.local.save(); f = form(TermCommand(text: "ffmpeg -i in.mov out.mp4")); wait { !answers.isEmpty }; check(asked.count == before + 1, "the other one is asked anew"); answers.removeFirst().resume(returning: nil); rest()
    check(stands(f) == "ffmpeg in.mov", "no small model: the rules' name stays")
    TermNamingMode.off.save(); f = form(TermCommand(text: "docker logs -f web", group: "Docker")); check(stands(f).hasPrefix("e.g.") && chips(f).isEmpty, "off is off"); f.go(); check(kept?.name == "", "and saves none")
    do {
        let d = UserDefaults(suiteName: "term-naming-test")!; defer { d.removePersistentDomain(forName: "term-naming-test") }
        for old in ["buddy", "", "x"] { d.set(old, forKey: TermNamingMode.key); check(TermNamingMode.saved(d) == .offline, "“\(old)” was saved: offline") }
        for m in TermNamingMode.allCases { m.save(d); check(TermNamingMode.saved(d) == m, "\(m) is kept") }
        func says(_ m: TermNamingMode, _ usable: Bool, _ name: String? = nil) -> String { TermSettings.words(m, .init(usable: usable, name: name)) }
        check(says(.haiku, true, "Haiku 9").contains("sent to Haiku 9") && says(.local, true, "small").contains("small on this Mac") && !says(.local, true, "small").contains("sent"), "the settings say where it goes")
        check(says(.local, true).contains("No small model is loaded") && says(.local, false).contains("Neither") && says(.haiku, false).contains("key"), "and why it can not be used")
        for (usable, on) in [(false, TermNamingMode.offline), (true, .offline), (false, .haiku)] {
            on.save(); TermNamer.look = { m in .init(usable: usable, name: m == .haiku ? "Haiku 9" : nil) }
            let st = TermSettings(paper, app: TermWindow.appLook()); st.frame = NSRect(x: 0, y: 0, width: 288, height: 700)
            let holder = NSWindow(contentRect: st.frame, styleMask: .borderless, backing: .buffered, defer: true); holder.isReleasedWhenClosed = false; holder.contentView = st; rest(); st.layoutSubtreeIfNeeded()
            let of = ["Offline", "Haiku", "On this Mac", "Off"].map { t in all(st, FormButton.self).first { $0.title == t }! }
            check(of.map(\.isEnabled) == [true, usable || on == .haiku, usable, true], "only what can be used can be picked: \(of.map(\.isEnabled))")
            check(of.allSatisfy { $0.isEnabled == ($0.alphaValue == 1) } && TermHint.of(of[1])?.name.hasPrefix(usable ? "Claude" : "Needs") == true && TermHint.of(of[2])?.name.contains(usable ? "loaded" : "not running") == true, "the others are grey and say why")
            check(zip(of, of.dropFirst()).allSatisfy { $0.frame.maxX <= $1.frame.minX } && of.last!.frame.maxX <= of.last!.superview!.bounds.width && of.allSatisfy { $0.frame.width >= $0.intrinsicContentSize.width }, "four fit in the narrow panel: \(of.map { ($0.frame.width, $0.intrinsicContentSize.width) })")
        }
    }

    // A field: its name in the middle while it is empty and at rest, up from the moment the keyboard comes, and down again when it is left empty.
    TermNamingMode.offline.save()
    f = form(TermCommand())
    let cmd = box(f, "Command"), grp = box(f, "Group")
    check(!cmd.isUp && cmd.sign.rise == 0 && all(cmd, NSTextField.self).filter { !($0 is TermInput) }.allSatisfy(\.isHidden), "at rest: the name in the middle, no example")
    f.focusFirst(); check(cmd.isUp && cmd.sign.rise == 1 && cmd.input.isActive && all(cmd, NSTextField.self).contains { !($0 is TermInput) && !$0.isHidden }, "the form opens at the command, its name up at once")
    let mid = NSPoint(x: 30, y: 12), hit = f.window!.contentView!.hitTest(grp.convert(mid, to: f.window!.contentView!.superview))
    check(hit === grp, "a click on the name is a click on the field: \(String(describing: hit))")
    grp.mouseDown(with: press("", 0)); wait { grp.sign.rise == 1 && cmd.sign.rise == 0 }
    check(grp.input.isActive && grp.isUp && !cmd.isUp && grp.sign.rise == 1 && cmd.sign.rise == 0, "the other is up, the one that was left goes down: \(grp.sign.rise) \(cmd.sign.rise)")
    put(f, "Command", "docker ps"); f.window!.makeFirstResponder(nil); rest(); check(cmd.isUp && !grp.isUp, "one with something in it stays up")
    check(box(form(TermCommand(name: "Old", text: "x"), new: false), "Name").sign.rise == 1, "filled already: up from the start")
    check(f.fields.allSatisfy { !($0.input.accessibilityLabel() ?? "").isEmpty && !$0.input.accessibilityLabel()!.contains("*") } && cmd.input.isAccessibilityRequired(), "the name is always read, and that it is needed")
    f = form(TermCommand()); f.go(); check(kept == nil && cmd !== box(f, "Command") && box(f, "Command").wrong && box(f, "Command").input.accessibilityHelp() == "The command is missing.", "what is missing is said at its field")
    f = form(TermCommand(text: "export API_TOKEN=abcd1234abcd1234abcd")); check((box(f, "Command").superview as! TermFieldRow).words.contains("password"), "a password in it is pointed out")
    // Every size: Save in sight, nothing past the edge.
    for size in [NSSize(width: 276, height: 208), NSSize(width: 288, height: 560), NSSize(width: 560, height: 560), NSSize(width: 276, height: 900)] {
        let many = (0..<20).map { TermSession.Kind.server("host-\($0)") }
        let forms: [TermForm] = [TermCommandForm(paper, TermCommand(), new: true, groups: []) { _ in nil }, TermServerForm(paper, nil, new: true, others: []) { _ in nil }, TermGroupForm(paper, TermGroup(), new: true, all: many, others: []) { _ in nil }, TermGroupForm(paper, TermGroup(), new: true, all: Array(many.prefix(3)), others: []) { _ in nil }]
        for g in forms {
            _ = hold(g, size); g.go(); g.layoutSubtreeIfNeeded()
            check(g.bounds.contains(g.save.convert(g.save.bounds, to: g)), "\(g.title) at \(size): Save is in sight")
            check(g.fields.allSatisfy { let r = $0.convert($0.bounds, to: g); return r.minX >= 16 && r.maxX <= size.width - 15.9 }, "\(g.title) at \(size): the fields are in the panel")
            if let l = all(g, TermTickList.self).first { let b = l.convert(l.bounds, to: g); check(l.room == nil || b.maxY <= g.save.convert(g.save.bounds, to: g).minY, "its list ends over Save") }
        }
    }
    // Group: ticks, and what is still missing.
    var made: TermGroup?
    let gf = hold(TermGroupForm(paper, TermGroup(places: ["saved:a"]), new: true, all: [.local] + servers.map { .saved($0) }, others: [group]) { made = $0; return nil })
    gf.go(); check(made == nil, "one server is too few"); all(gf, TermTickRow.self).first { $0.id == "saved:b" }!.performClick(nil); put(gf, "Group name", "shop"); gf.go(); check(made == nil && box(gf, "Group name").wrong, "a name that is taken")
    put(gf, "Group name", "Mine"); gf.go(); check(made?.name == "Mine" && made?.places == ["saved:a", "saved:b"], "and then it is kept")

    // On the panel of the window. The shown state is as a click would leave it.
    TermAside.isOpen = nil
    let panel = { all(w.contentView!, TermPanel.self)[0] }
    func settle() { w.contentView!.layoutSubtreeIfNeeded() }
    func keyboard() -> NSView? { let r = w.firstResponder as? NSView; return (r as? NSTextView)?.delegate as? NSView ?? r }
    func rowsNow() -> Int { w.store.commands.count }
    w.setContentSize(NSSize(width: 1100, height: 640)); w.contentView!.frame.size = NSSize(width: 1100, height: 640)
    w.newPage(); settle(); if w.root.shown { w.run(.commands) }; settle()
    check(!w.root.shown, "the panel is shut at the Station")
    w.start.onAddCommand(); settle()
    check(w.root.shown && panel().isForm && keyboard() === panel().form!.fields[0].input && w.attachedSheet == nil, "a form opens the panel, no sheet, the cursor in it")
    panel().form!.back(); settle(); check(!w.root.shown && panel().form == nil && keyboard()?.isDescendant(of: w.start) == true, "back: shut again, the keyboard at the Station: \(String(describing: keyboard()))")
    // A draft: another page and another tab leave it; back asks once.
    w.start.onAddCommand(); put(panel().form!, "Command", "docker ps -a"); settle()
    let draft = panel().form!
    w.run(.settings); settle(); check(panel().page == .settings && !panel().isForm && panel().form === draft && draft.isHidden, "another page: the form waits")
    w.run(.settings); settle(); check(panel().isForm && field(draft, "Command").stringValue == "docker ps -a" && draft.hasKeyboard, "and back at it")
    w.pick(0); settle(); check(w.space!.body == .screens && w.root.shown && panel().isForm, "another tab: it stays beside the terminal")
    // With typing in all on, what is typed in the form goes to no screen.
    w.space!.together = true; for x in w.space!.panes { seen[ObjectIdentifier(x)] = text(x) }
    draft.fields[0].focus(); (w.firstResponder as! NSTextView).insertText("Z", replacementRange: none); came("", to: [], "typing in the form"); check(field(draft, "Command").stringValue.contains("Z"), "it is in the form")
    check(w.performKeyEquivalent(with: press("b", 11, .command)) && draft.hasKeyboard, "Cmd-B leaves the cursor in the form"); w.space!.together = false
    w.focusScreen(); check(w.firstResponder is TermView && panel().isForm, "the terminal can be used beside it")
    // Other colours: made anew with what was typed.
    w.build(); settle(); check(panel().form !== draft && panel().form != nil && field(panel().form!, "Command").stringValue.contains("docker ps -a"), "a new look keeps the draft")
    let now = panel().form!, had = rowsNow()
    now.focus(); now.back(); check(now.isAsking && panel().form === now && keyboard() === now.stay, "back asks, on the panel, and Return goes on writing")
    now.back(); check(!now.isAsking && now.hasKeyboard, "Esc again: go on writing")
    now.back(); now.drop.performClick(nil); settle(); check(panel().form == nil && rowsNow() == had, "let go: nothing is kept")
    check(w.root.shown == (TermAside.isOpen ?? (w.current?.kind != .local)), "and the panel is as it was here")
    w.start.onAddCommand(); put(panel().form!, "Command", "one"); check(!w.windowShouldClose(w) && panel().form!.isAsking, "the window asks for what was typed too"); panel().form!.stay.performClick(nil); panel().form!.back(); panel().form!.drop.performClick(nil); settle()
    // Another form over a draft: asked first.
    w.start.onAddCommand(); put(panel().form!, "Command", "one"); let a1 = panel().form!; w.start.onServer(nil); check(panel().form === a1 && a1.isAsking, "one at a time")
    a1.drop.performClick(nil); check(panel().form is TermServerForm, "then the other one opens"); panel().form!.back(); settle()
    // From the history and the library: the same page again, with what was looked for.
    if !w.root.shown { w.run(.commands) }; settle(); panel().showLibrary("docker"); settle()
    let find = all(panel(), NSTextField.self).first { $0.stringValue == "docker" }!
    w.makeFirstResponder(find); panel().library.onKeep(TermRecipe.groups("docker")[0].list[0]); settle()
    check(panel().isForm && panel().page == .library && keyboard() === panel().form!.fields.first { $0.input.accessibilityLabel() == "Name" }!.input, "saving from the library: the command is there, the cursor at its name")
    let count = rowsNow(); panel().form!.go(); settle()
    check(rowsNow() == count + 1 && panel().page == .library && find.stringValue == "docker" && !find.isHiddenOrHasHiddenAncestor && keyboard() === find, "saved, and back at the same search")
    // A server saved at the Station is seen there.
    w.newPage(); settle(); w.start.onServer(nil); put(panel().form!, "Address", "203.0.113.99"); put(panel().form!, "Name", "Brand new"); panel().form!.go(); settle()
    check(rows(w.start).contains { if case .place(let k) = $0.goal { k.server == "Brand new" } else { false } } && panel().form == nil, "the new server is in the list")
    // The smallest window: over the page, and gone after.
    w.setContentSize(NSSize(width: 560, height: 320)); w.contentView!.frame.size = NSSize(width: 560, height: 320); settle()
    if w.root.shown { w.run(.commands) }; settle()
    w.start.onServer(nil); settle(); check(w.root.over && panel().isForm && panel().bounds.contains(panel().form!.save.convert(panel().form!.save.bounds, to: panel())), "smallest window: over the page, Save in sight")
    look("a form"); panel().form!.back(); settle(); check(!w.root.shown, "and gone after")

    w.tabs.flatMap(\.panes).forEach { $0.close() }
    TermWindow.hangUp()
    print(failed == 0 ? "\(ran) terminal window checks passed" : "\(failed) of \(ran) FAILED")
    try? FileManager.default.removeItem(at: home)
    exit(failed == 0 ? 0 : 1)
}
MainActor.assumeIsolated { begin() }
