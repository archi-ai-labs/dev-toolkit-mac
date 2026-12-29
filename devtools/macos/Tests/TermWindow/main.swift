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
    func field(_ f: TermSheet, _ says: String) -> NSTextField { all(f.contentView!, NSTextField.self).first { $0.accessibilityLabel() == says }! }
    func put(_ f: TermSheet, _ says: String, _ words: String) { let t = field(f, says); t.stringValue = words; (f as NSTextFieldDelegate).controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: t)) }
    func stands(_ f: TermSheet) -> String { field(f, "Name").placeholderAttributedString?.string ?? "" }
    func chips(_ f: TermSheet) -> [TermNameChip] { f.contentView!.layoutSubtreeIfNeeded(); return all(f.contentView!, TermNameChip.self) }
    let has = [("docker logs -f api", "Log api"), ("docker logs -f worker", "Log worker")].map { TermCommand(name: $0.1, text: $0.0, group: "Docker") }
    var kept: TermCommand?
    func form(_ c: TermCommand, new: Bool = true) -> TermCommandSheet { kept = nil; return TermCommandSheet(paper, c, new: new, groups: ["Docker"], all: has) { kept = $0; return nil } }

    TermNamingMode.offline.save()
    var asked: [String] = []; TermNamer.ask = { _, _, q in asked.append(q); return "never" }; TermNamer.rest = .milliseconds(20)
    var f = form(TermCommand(text: "docker logs -f web", group: "Docker")); f.fit()
    let high = f.frame.height, down = field(f, "Group").convert(NSPoint.zero, to: nil).y
    check(stands(f) == "Log web" && field(f, "Name").stringValue.isEmpty && chips(f).count == 2, "the best stands there, two under it: \(stands(f)) \(chips(f).map(\.title))")
    f.go(); check(kept?.name == "Log web", "Save takes it untouched")
    f = form(TermCommand(text: "docker logs -f web", group: "Docker")); put(f, "Name", "Mine"); f.go()
    check(kept?.name == "Mine" && chips(f).isEmpty, "what is typed is kept, and no more is offered")
    f = form(TermCommand(text: "docker logs -f web", group: "Docker")); let second = chips(f)[0].title; chips(f)[0].performClick(nil)
    check(field(f, "Name").stringValue == second && chips(f).map(\.title).contains("Log web"), "a click takes one, and the first can be had back")
    f.go(); check(kept?.name == second, "and it is kept")
    f = form(TermCommand()); f.fit(); check(chips(f).isEmpty && stands(f).hasPrefix("e.g."), "nothing yet: the example")
    put(f, "Command", "docker logs -f web"); put(f, "Group", "Docker")
    check(stands(f) == "Log web" && f.frame.height == high && field(f, "Group").convert(NSPoint.zero, to: nil).y == down, "names come and nothing moves")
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
    check(stands(f) == "Convert video" && chips(f).map(\.title) == ["Video to MP4", "MOV into MP4"], "its names come in: \(stands(f))")
    chips(f)[0].performClick(nil); check(chips(f).map(\.title) == ["Convert video", "MOV into MP4"], "taking one keeps the others"); f.go(); check(kept?.name == "Video to MP4", "and it is kept")
    f = form(TermCommand(text: "ffmpeg -i in.mov out.mp4")); wait { stands(f) == "Convert video" }; check(asked.count == 1 && stands(f) == "Convert video", "the same is not asked twice")
    // A late answer.
    f = form(TermCommand(text: "ffmpeg -i b.mov b.mp4")); wait { !answers.isEmpty }; put(f, "Name", "Mine")
    answers.removeFirst().resume(returning: "Late"); rest(); check(field(f, "Name").stringValue == "Mine" && chips(f).isEmpty, "late: what was typed stands"); f.go(); check(kept?.name == "Mine", "and is kept")
    f = form(TermCommand(text: "ffmpeg -i c.mov c.mp4")); wait { !answers.isEmpty }; put(f, "Command", "docker ps")
    answers.removeFirst().resume(returning: "Old one"); rest(); check(stands(f) != "Old one", "late for another command: not used")
    // Broken, or none.
    f = form(TermCommand(text: "cd /srv/shop && ffmpeg -i d.mov d.mp4")); wait { !answers.isEmpty }; let own = stands(f); answers.removeFirst().resume(returning: nil); rest(); check(stands(f) == own && f.attachedSheet == nil, "no answer: as it was")
    // Never asked: a secret, a server.
    let before = asked.count
    for t in ["export API_TOKEN=abcd1234abcd1234abcd", "rsync x deploy@203.0.113.10:/srv"] { f = form(TermCommand(text: t)); rest() }
    let sv = TermServerSheet(paper, TermServer(address: "api.shop.example", user: "deploy"), new: true, others: servers) { _ in nil }; rest()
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

    w.tabs.flatMap(\.panes).forEach { $0.close() }
    TermWindow.hangUp()
    print(failed == 0 ? "\(ran) terminal window checks passed" : "\(failed) of \(ran) FAILED")
    try? FileManager.default.removeItem(at: home)
    exit(failed == 0 ? 0 : 1)
}
MainActor.assumeIsolated { begin() }
