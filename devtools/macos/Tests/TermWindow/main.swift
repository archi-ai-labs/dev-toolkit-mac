import AppKit
import Security

// The terminal's window, never put on the screen: who gets what is typed, and what the buttons say. Servers are made up, and in place of
// ssh is a small program that says back what it was sent. The clipboard is not touched.

/// Settings of this run alone, in memory. The real ones go by the name of the program, so two runs at once (two builds, say) changed each
/// other's: one turned the naming off, and the other waited for a question that never came.
final class OwnSettings: UserDefaults {
    private var kept: [String: Any] = [:]
    override func object(forKey k: String) -> Any? { kept[k] ?? super.object(forKey: k) }
    override func string(forKey k: String) -> String? { object(forKey: k) as? String }
    override func stringArray(forKey k: String) -> [String]? { object(forKey: k) as? [String] }
    override func bool(forKey k: String) -> Bool { (object(forKey: k) as? NSNumber)?.boolValue ?? false }
    override func integer(forKey k: String) -> Int { (object(forKey: k) as? NSNumber)?.intValue ?? 0 }
    override func double(forKey k: String) -> Double { (object(forKey: k) as? NSNumber)?.doubleValue ?? 0 }
    override func set(_ v: Any?, forKey k: String) { kept[k] = v }
    override func set(_ v: Bool, forKey k: String) { kept[k] = v }
    override func set(_ v: Int, forKey k: String) { kept[k] = v }
    override func set(_ v: Double, forKey k: String) { kept[k] = v }
    override func removeObject(forKey k: String) { kept[k] = nil }
    /// From here on `UserDefaults.standard` is this one, for the app's code too.
    static func use() {
        let own = OwnSettings(suiteName: "term-window-test-\(getpid())")!   // nothing is ever written under this name
        let get: @convention(block) (AnyObject) -> UserDefaults = { _ in own }
        method_setImplementation(class_getClassMethod(UserDefaults.self, #selector(getter: UserDefaults.standard))!, imp_implementationWithBlock(get))
    }
}

@MainActor func begin() {
    OwnSettings.use()
    var ran = 0, failed = 0
    func check(_ ok: Bool, _ what: @autoclosure () -> String, line: Int = #line) { ran += 1; if !ok { failed += 1; print("FAIL line \(line): \(what())") } }
    func all<T: NSView>(_ v: NSView, _: T.Type) -> [T] { v.subviews.flatMap { ($0 as? T).map { [$0] } ?? [] + all($0, T.self) } }

    check(UserDefaults.standard is OwnSettings, "settings of its own")
    let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("term-window-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    let ssh = home.appendingPathComponent("ssh")
    try! "#!/bin/sh\nstty raw -echo\nprintf ready\nexec cat -v -t -u\n".write(to: ssh, atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: ssh.path)
    // Passwords of servers go to a keychain of this run alone; without one nothing is run.
    var chain: SecKeychain?
    guard SecKeychainCreate(home.appendingPathComponent("own.keychain").path, 4, "test", false, nil, &chain) == errSecSuccess, let chain else { print("FAILED: no keychain of its own"); exit(1) }
    TermSafe.file = chain; TermSafe.service = "local.devtools.test.\(getpid())"; TermPass.isSSH = { _ in true }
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
    /// Long, for a Mac with much to do: only a check that fails ever waits to the end.
    func wait(_ ok: () -> Bool) { let end = Date().addingTimeInterval(20); while !ok(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } }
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
    func answer(_ s: String?, line: Int = #line) { check(!answers.isEmpty, "somebody was asked", line: line); if !answers.isEmpty { answers.removeFirst().resume(returning: s) } }
    func rest() { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    f = form(TermCommand(text: "docker logs -f web", group: "Docker")); rest(); check(asked.isEmpty, "the rules are sure: it is not asked")
    f = form(TermCommand()); for t in ["f", "ffm", "ffmpeg -i a", "ffmpeg -i in.mov out.mp4"] { put(f, "Command", t) }
    wait { !answers.isEmpty }; rest()
    check(asked.count == 1 && asked[0].hasSuffix("ffmpeg -i in.mov out.mp4 =>"), "one question, once the typing rests: \(asked)")
    answer("1. Convert video\n2. Video to MP4\n3. MOV into MP4"); wait { stands(f) == "Convert video" }
    check(stands(f) == "Convert video" && chips(f).map(\.name) == ["Video to MP4", "MOV into MP4"], "its names come in: \(stands(f))")
    chips(f)[0].performClick(nil); check(chips(f).map(\.name) == ["Convert video", "MOV into MP4"], "taking one keeps the others"); f.go(); check(kept?.name == "Video to MP4", "and it is kept")
    f = form(TermCommand(text: "ffmpeg -i in.mov out.mp4")); wait { stands(f) == "Convert video" }; check(asked.count == 1 && stands(f) == "Convert video", "the same is not asked twice")
    // Not while the command is being typed: only once its field is left.
    f = form(TermCommand()); let line = field(f, "Command"), n = asked.count; f.window!.makeFirstResponder(line)
    line.currentEditor()!.string = "ffmpeg -i e.mov"; put(f, "Command", "ffmpeg -i e.mov"); f.window!.makeFirstResponder(line); rest(); rest()
    check((line as! TermInput).isActive && asked.count == n && stands(f) == "ffmpeg e.mov", "while it is typed nobody is asked, the rules' name stands: \(stands(f))")
    f.window!.makeFirstResponder(field(f, "Name")); wait { !answers.isEmpty }; check(asked.count == n + 1 && asked.last!.hasSuffix("ffmpeg -i e.mov =>"), "it is asked once the field is left")
    f.window!.makeFirstResponder(line); rest(); f.window!.makeFirstResponder(field(f, "Name")); rest(); check(asked.count == n + 1, "back and away again, the same command: not asked twice")
    answer("Convert e"); wait { stands(f) == "Convert e" }; check(stands(f) == "Convert e", "and its answer still comes in")
    // A late answer.
    f = form(TermCommand(text: "ffmpeg -i b.mov b.mp4")); wait { !answers.isEmpty }; put(f, "Name", "Mine")
    answer("Late"); rest(); check(field(f, "Name").stringValue == "Mine" && chips(f).isEmpty, "late: what was typed stands"); f.go(); check(kept?.name == "Mine", "and is kept")
    f = form(TermCommand(text: "ffmpeg -i c.mov c.mp4")); wait { !answers.isEmpty }; put(f, "Command", "docker ps")
    answer("Old one"); rest(); check(stands(f) != "Old one", "late for another command: not used")
    // Broken, or none.
    f = form(TermCommand(text: "cd /srv/shop && ffmpeg -i d.mov d.mp4")); wait { !answers.isEmpty }; let own = stands(f); answer(nil); rest(); check(stands(f) == own, "no answer: as it was")
    // Never asked: a secret, a server.
    let before = asked.count
    for t in ["export API_TOKEN=abcd1234abcd1234abcd", "rsync x deploy@203.0.113.10:/srv"] { f = form(TermCommand(text: t)); rest() }
    let sv = hold(TermServerForm(paper, TermServer(address: "api.shop.example", user: "deploy"), new: true, others: servers) { _ in nil }); rest()
    check(stands(sv) == "API shop" && asked.count == before && answers.isEmpty, "a secret and a server are never told: \(stands(sv))")
    TermNamingMode.local.save(); f = form(TermCommand(text: "ffmpeg -i in.mov out.mp4")); wait { !answers.isEmpty }; check(asked.count == before + 1, "the other one is asked anew"); answer(nil); rest()
    check(stands(f) == "ffmpeg in.mov", "no small model: the rules' name stays")
    TermNamingMode.off.save(); f = form(TermCommand(text: "docker logs -f web", group: "Docker")); check(stands(f).hasPrefix("e.g.") && chips(f).isEmpty, "off is off"); f.go(); check(kept?.name == "", "and saves none")
    do {
        let d = UserDefaults(suiteName: "term-naming-test-\(getpid())")!; defer { d.removePersistentDomain(forName: "term-naming-test-\(getpid())") }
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
            check(g.fields.filter { !$0.isHiddenOrHasHiddenAncestor }.allSatisfy { let r = $0.convert($0.bounds, to: g); return r.minX >= 16 && r.maxX <= size.width - 15.9 }, "\(g.title) at \(size): the fields are in the panel")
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
    w.pick(0); settle(); let usual = w.root.shown
    w.newPage(); settle(); if w.root.shown { w.run(.commands) }; settle()
    check(!w.root.shown, "the panel is shut at the Station")
    w.start.onAddCommand(); settle()
    check(w.root.shown && panel().isForm && keyboard() === panel().form!.fields[0].input && w.attachedSheet == nil, "a form opens the panel, no sheet, the cursor in it")
    check(all(panel(), FormButton.self).filter { !$0.isHiddenOrHasHiddenAncestor && $0.convert($0.bounds, to: panel()).maxY < 48 }.count == 1, "over a form there is only the way back, no other pages")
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
    check(w.root.shown == usual, "and the panel is as it was here")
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

    // MARK: No boxes over the window. What is removed goes at once, with the way back; what would be lost for good is asked on the panel.

    /// Nothing is ever put over the window.
    func still(_ what: String, line: Int = #line) { check(w.attachedSheet == nil && NSApp.modalWindow == nil && w.childWindows?.isEmpty != false, "\(what): a box over the window", line: line) }
    func grow(_ x: CGFloat, _ y: CGFloat) { w.setContentSize(NSSize(width: x, height: y)); w.contentView!.frame.size = NSSize(width: x, height: y); settle() }
    func open(_ on: Bool) { if w.root.shown != on { w.run(.commands) }; settle() }
    let undoKey = press("z", 6, .command), escKey = press("\u{1b}", 53), returnKey = press("\r", 36)
    let foot = { w.root.notice }
    func deed(_ v: [TermDeed], _ name: String) { v.first { $0.name == name }!.run() }
    func card(_ id: String) -> TermCard? { all(panel(), TermCard.self).first { $0.identifier?.rawValue == "card " + id } }
    grow(1100, 640); w.pick(0); open(true); panel().turn(to: .commands); settle()
    let st = w.store, was = (st.servers, st.commands, st.groups, Set(st.folders))
    func whole() -> Bool { st.servers == was.0 && st.commands == was.1 && st.groups == was.2 && Set(st.folders) == was.3 }
    let one = st.commands[0], two = st.commands[1]
    // Pointed at, or reached with the keyboard, a command has Run and Paste; a click only opens it.
    do {
        var ran: [String] = [], pasted: [String] = []
        let run = panel().onRun, paste = panel().onPaste; defer { panel().onRun = run; panel().onPaste = paste }
        panel().onRun = { ran.append($0.text) }; panel().onPaste = { pasted.append($0.text) }
        func point(_ v: NSView, _ on: Bool) {
            let e = NSEvent.enterExitEvent(with: on ? .mouseEntered : .mouseExited, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
            if on { v.mouseEntered(with: e) } else { v.mouseExited(with: e) }; settle()
        }
        func quick(_ v: NSView) -> [TermQuick] { all(v, TermQuick.self).filter { !$0.isHiddenOrHasHiddenAncestor } }
        func lift(_ c: TermCard) -> CGFloat { c.subviews.filter { !($0 is NSButton) && !$0.isHidden }.map(\.frame.maxY).max() ?? 0 }
        let words = panel().deck.words; panel().turn(to: .library); panel().library.find("docker"); settle()
        let list = all(panel().library, TermCard.self), places = list.map(\.frame)
        let plain = list.first { $0.face.code == "docker ps" }!, changes = list.first { $0.face.code == "docker compose up -d" }!, asks = list.first { !$0.face.asks.isEmpty }!
        check(list.allSatisfy { quick($0).isEmpty }, "nothing on a line until it is pointed at")
        check(zip(places, places.dropFirst()).allSatisfy { $1.minY <= $0.minY || $1.minY - $0.maxY >= 20 }, "two commands stand clearly apart")
        for c in list {
            point(c, true); let b = quick(c)
            check(b.map(\.title) == (c.face.acts.count > 1 ? ["Run", "Paste"] : ["Paste"]), "\(c.face.code): \(b.map(\.title))")
            check(b.allSatisfy { c.bounds.contains($0.frame) } && c.superview?.subviews.last === c && lift(c) >= c.bounds.height, "\(c.face.code): its buttons are on its own line, and it lies over the others")
            let box = c.subviews.first { !($0 is NSButton) && !$0.isHidden }!.frame
            check(b.allSatisfy { $0.frame.minY - box.minY >= 7 && box.maxX - $0.frame.maxX >= 8 } && zip(b, b.dropFirst()).allSatisfy { $1.frame.minX - $0.frame.maxX >= 6 }, "\(c.face.code): room round each button")
            let over = c.convert(box, to: c.superview), rest = c.superview!.subviews.filter { $0 !== c }
            check(rest.allSatisfy { ($0.alphaValue == 0) == $0.frame.insetBy(dx: 0, dy: 3).intersects(over) }, "\(c.face.code): what it covers in part goes, nothing else")
            check(box.height > c.bounds.height + 22 || rest.allSatisfy { !$0.frame.insetBy(dx: 0, dy: -2).intersects(over) }, "\(c.face.code): up to two lines of it touch no other")
            check(list.map(\.frame) == places && !c.isOpen, "\(c.face.code): no line has moved")
            point(c, false); check(quick(c).isEmpty && list.allSatisfy { $0.alphaValue == 1 }, "\(c.face.code): and gone again")
        }
        point(plain, true); check(lift(plain) <= plain.bounds.height + 6, "a short one is hardly larger"); quick(plain)[0].performClick(nil); quick(plain)[1].performClick(nil)
        check(ran == ["docker ps"] && pasted == ["docker ps"] && !plain.isOpen, "one press: \(ran) \(pasted)"); point(plain, false)
        point(changes, true); check(changes.face.warns != nil && lift(changes) > changes.bounds.height + 6, "one that changes something says so beside Run"); point(changes, false)
        point(asks, true); check(asks.face.acts.count == 1 && quick(asks).count == 1, "one with a word missing can not be run"); point(asks, false)
        panel().library.focusFirst(); check(w.firstResponder === list.min { $0.frame.minY < $1.frame.minY }, "the first is the first, whatever was pointed at")
        point(plain, true); plain.performClick(nil); settle(); check(plain.isOpen && quick(plain).isEmpty && ran.count == 1 && pasted.count == 1, "a click opens it and runs nothing")
        plain.performClick(nil); settle(); check(!plain.isOpen && quick(plain).count == 2, "shut again, still pointed at"); point(plain, false)
        func beat() { RunLoop.main.run(until: Date().addingTimeInterval(0.03)); settle() }
        w.makeFirstResponder(plain); beat(); check(quick(plain).count == 2, "the keyboard brings them too")
        w.makeFirstResponder(quick(plain)[1]); beat(); check(quick(plain).count == 2, "and they stay while it is on one")
        quick(plain)[1].keyDown(with: press("\r", 36)); check(pasted.count == 2 && ran.count == 1, "Return presses that one")
        w.makeFirstResponder(changes); beat(); check(quick(plain).isEmpty && quick(changes).count == 2, "on the next line they are there")
        check(TermCardActs().face(one, name: one.title, mine: true, types: false).quick.isEmpty, "none where there is no terminal")
        check(TermCardActs().face(one, name: one.title, mine: true, types: true, screens: 3).quick.map(\.brief) == ["Run in 3", "Paste in 3"], "how many get it is said before the press")
        let long = TermCard(TermCardActs().face(TermCommand(text: String(repeating: "word/", count: 60)), name: "Long", mine: true, types: true), paper); long.frame = NSRect(x: 0, y: 0, width: 270, height: TermCard.height)
        point(long, true); long.layoutSubtreeIfNeeded(); check(lift(long) > 100, "all of a long one: \(lift(long))")
        panel().library.find(""); panel().turn(to: .commands); panel().deck.find(words); settle()
    }
    // One surface: the screens, what is round them and the bars have one colour; only the panel has another. Words are readable on all of it.
    check(w.backgroundColor == w.look.ground && w.stage.panes.allSatisfy { $0.layer?.backgroundColor == w.look.ground.cgColor } && w.strip.layer?.backgroundColor == w.look.ground.cgColor, "the screens, the gaps and the tabs are one colour")
    check(panel().look.ground != w.look.ground && panel().layer?.borderWidth == 0 && w.stage.layer?.borderWidth == 0, "the panel has its own, and no edges")
    for t in TermTheme.allCases { for name in BuddyTheme.allCases.map(\.rawValue) { for dark in [true, false] {
        let l = t.look(FormLook(.of(theme: name), dark: dark)), p = l.panel, lit = p.shade(0.09), who = "\(t) \(name) \(dark)"
        for (a, b, what) in [(l.ink, l.ground, "ink"), (l.quiet, l.ground, "quiet"), (p.ink, p.ground, "panel ink"), (p.quiet, p.ground, "panel quiet"), (p.on(lit).quiet, lit, "quiet on the lit line"), (p.ink, p.shade(0.25), "Run held down"), (l.quiet, p.ground, "the name of a screen")] {
            check(FormLook.contrast(a, b) >= 4.5, "\(who), \(what): \(FormLook.contrast(a, b))")
        }
        check(FormLook.contrast(p.ground, l.ground) < 1.25, "\(who): the panel is only a little apart")
        for (i, v) in (t.palette ?? []).enumerated() where i > 0 && !(t == .paper && i == 15) { check(FormLook.contrast(FormLook.colour(String(format: "#%06x", v)), l.ground) >= 4.5, "\(who): letters of colour \(i)") }
    } } }
    deed(card(one.id)!.face.menu, "Remove"); settle(); still("removing a command")
    check(!st.commands.contains { $0.id == one.id } && foot().says == "Removed “\(one.title)”" && !foot().slim && panel().frame.contains(foot().frame), "a command goes at once, and the foot of the panel says so: \(foot().says)")
    check(all(foot(), FormButton.self).allSatisfy { $0.isHidden || foot().bounds.contains($0.frame) }, "its buttons are in it")
    deed(card(two.id)!.face.menu, "Remove"); check(foot().ways.count == 2, "a second one")
    w.tell("Something else"); check(foot().says == "Something else" && foot().ways.count == 2, "a word in between loses neither")
    w.focusScreen(); check(!w.performKeyEquivalent(with: undoKey) && foot().ways.count == 2, "Cmd-Z in the shell is not ours")
    w.makeFirstResponder(nil); check(w.performKeyEquivalent(with: undoKey) && foot().ways.count == 1 && st.commands.contains { $0.id == two.id } && foot().says.contains(one.title), "Cmd-Z: the later one first, and the first can still come back")
    all(foot(), FormButton.self).first { $0.title == "Undo" }!.performClick(nil); check(whole() && foot().isHidden, "both are where they were")
    check(!w.performKeyEquivalent(with: undoKey), "nothing left to undo")
    let held = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil, characters: "z", charactersIgnoringModifiers: "z", isARepeat: true, keyCode: 6)!
    deed(card(one.id)!.face.menu, "Remove"); w.makeFirstResponder(nil); check(w.performKeyEquivalent(with: held) && foot().ways.count == 1, "held down it does not go on"); foot().undo()
    // Server, group of servers, group of commands.
    w.start.onRemoveServer(st.servers[0]); check(st.servers.count == was.0.count - 1 && foot().says.contains("The group “Shop” is without it now"), "a server: \(foot().says)"); foot().undo(); check(whole(), "is back, in its group too")
    w.pick(w.tabs.count - 1); w.newPage(); open(true); w.makeFirstResponder(nil); w.start.onRemoveGroup(st.groups[0]); check(keyboard()?.isDescendant(of: w.start) == true, "removed at the Station: the keyboard stays there"); foot().undo()
    w.start.onRemoveGroup(st.groups[0]); check(st.groups.count == was.2.count - 1, "a group"); foot().undo(); check(whole(), "is back")
    let folder = "Machine", foldKey = "commands/" + folder
    if TermFolds.saved().isOpen(foldKey) { var f = TermFolds.saved(); f.turn(foldKey); f.save() }
    w.start.deck.onUngroup(folder); check(!st.folders.contains(folder) && TermFolds.saved().isOpen(foldKey), "a group of commands"); foot().undo(); check(whole() && !TermFolds.saved().isOpen(foldKey), "is back with its commands, folded as it was")
    do { var f = TermFolds.saved(); f.turn(foldKey); f.save() }
    still("removing"); w.recall.clear()
    for i in 0..<3 { w.recall.add("ran \(i)", place: "local", name: "", at: Date().addingTimeInterval(Double(i) - 10)) }
    let past = w.recall.all
    panel().past.onRemove(past[1]); check(w.recall.all.count == 2 && foot().says == "Removed “ran 1” from the history", "a line of the history"); foot().undo(); check(w.recall.all == past, "is back")
    panel().past.onClear(); check(w.recall.all.isEmpty, "all of it"); foot().undo(); check(w.recall.all == past, "is back"); still("the history")
    TermNotice.time = 0.05; w.start.onRemoveGroup(st.groups[0]); let went = foot(); wait { went.isHidden }; check(went.isHidden && !went.canUndo && !w.performKeyEquivalent(with: undoKey), "after its time it is gone, and so is the way back")
    try! st.put(was.2[0]); TermNotice.time = 8

    // The panel is shut: the same line at the foot of the window.
    open(false); w.tell("A word"); settle(); check(foot().slim && foot().frame.minY > w.contentView!.bounds.height - 40, "with the panel shut it is at the window's foot"); foot().close()
    let gone = TermGroup(id: "gone", name: "Gone", places: ["config:x", "config:y"]); w.start.onGroup(gone); check(foot().says.contains("Not opened") && all(foot(), FormButton.self).contains { $0.title == "Edit the group" && !$0.isHidden }, "nothing to open: said in words, with the way to put it right: \(foot().says)"); still("a group that is gone"); foot().close()

    // A question. In place of ssh: a program that fills the screen.
    let full = home.appendingPathComponent("full"); try! "#!/bin/sh\nstty raw -echo\nprintf '\\033[?1049h'\nexec cat\n".write(to: full, atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: full.path)
    func busy() -> TermSession { TermWindow.ssh = full.path; w.newPage(); w.open([.saved(servers[0])]); TermWindow.ssh = ssh.path; let s = w.current!; wait { s.busyWith != nil }; settle(); return s }
    let run = busy(), tabs = w.tabs.count
    open(false); w.focusScreen(); w.run(.close); settle(); still("closing with a program running")
    let ask = { panel().guest as? TermAsk }
    check(w.root.shown && ask() != nil && w.tabs.count == tabs && w.sessions.contains { $0 === run }, "a program is running: the panel opens and asks, and nothing is closed yet")
    check(ask()!.safe.title == "Cancel" && keyboard() === ask()!.safe && ask()!.buttons.first!.title == "Close and stop" && ask()!.question.title.contains("End"), "the safe answer has the keyboard")
    check(ask()!.safe.frame.minY - ask()!.subviews.compactMap { $0 as? NSTextField }.map(\.frame.maxY).max()! < 30, "the buttons are right under the words")
    look("a question"); (keyboard() as! FormButton).keyDown(with: returnKey); settle()
    check(ask() == nil && w.tabs.count == tabs && run.busyWith != nil && !w.root.shown && w.firstResponder is TermView, "Return never closes: the panel is shut again and the keyboard in the terminal")
    w.run(.close); settle(); w.firstResponder!.keyDown(with: escKey); settle(); check(ask() == nil && w.tabs.count == tabs && !w.root.shown, "Esc: the same")
    w.run(.close); w.run(.close); settle(); check(all(panel(), TermAsk.self).count == 1, "asked twice is one question")
    w.run(.commands); settle(); check(ask() == nil && !w.root.shown && w.tabs.count == tabs, "the panel's own key: no answer, nothing closed")
    // A draft waits under it.
    w.start.onAddCommand(); put(panel().form!, "Command", "half written"); let half = panel().form!; w.focusScreen(); w.run(.close); settle()
    check(ask() != nil && half.isHidden && panel().form === half, "the question is in place of the form")
    ask()!.safe.performClick(nil); settle(); check(ask() == nil && panel().isForm && !half.isHidden && field(half, "Command").stringValue == "half written", "and the draft is there again")
    half.back(); half.drop.performClick(nil); settle()
    // Another tab comes to the front: the question goes, unanswered.
    w.run(.close); settle(); w.pick(0); settle(); check(ask() == nil && w.tabs.count == tabs, "another tab: the question is over")
    w.pick(tabs - 1); settle()
    // The window: asked, and shut only on yes.
    check(!w.windowShouldClose(w) && ask()?.question.title.contains("End") == true, "the window asks too"); ask()!.safe.performClick(nil); settle(); check(w.tabs.count == tabs, "and stays")
    // It ends by itself while it is asked about.
    open(true); w.run(.close); settle(); check(ask() != nil, "asked with the panel open")
    ask()!.buttons[0].performClick(nil); settle(); check(ask() == nil && !w.sessions.contains { $0 === run } && w.tabs.count == tabs - 1, "yes: closed"); w.pick(0); settle(); check(w.root.shown, "and beside a terminal the panel is open as it was")
    // Every size: the buttons are in sight.
    let again = busy(); _ = again
    for z in [NSSize(width: 560, height: 320), NSSize(width: 1100, height: 640)] {
        grow(z.width, z.height); w.run(.close); settle()
        check(ask()!.buttons.allSatisfy { panel().bounds.contains($0.convert($0.bounds, to: panel())) } , "the buttons are in sight at \(z)"); ask()!.safe.performClick(nil); settle()
    }
    w.run(.close); settle(); ask()!.buttons[0].performClick(nil); settle()

    // Files: what cannot be taken back is asked on the panel; the safe answer has the keyboard.
    var did: [String] = []
    w.ask(TermQuestion(head: "Copy files", title: "There already", words: "Cannot be undone.", acts: [.init(name: "Keep both", safe: true) { did.append("both") }, .init(name: "Replace") { did.append("over") }])); settle()
    check(ask()!.safe.title == "Keep both" && ask()!.buttons.map(\.title) == ["Keep both", "Replace", "Cancel"], "three answers"); (keyboard() as! FormButton).keyDown(with: returnKey); check(did == ["both"], "Return keeps both, it never replaces")
    let mac = home.appendingPathComponent("files"); try! FileManager.default.createDirectory(at: mac, withIntermediateDirectories: true); for n in ["one.txt", "two.txt"] { try! Data("x".utf8).write(to: mac.appendingPathComponent(n)) }
    w.openFiles(.saved(servers[2])); settle(); let desk = w.space!.page as! FileDesk, files = all(w.contentView!, TermFilesView.self)[0]
    desk.go(.mac, mac.path); wait { !desk[.mac].busy && desk[.mac].shown.count == 2 }; settle()
    files.remove(["one.txt"], on: .mac); settle(); still("removing files"); check(ask()!.question.words.contains("Trash") && ask()!.safe.title == "Cancel" && keyboard() === ask()!.safe, "this Mac: the Trash, and it is asked"); (keyboard() as! FormButton).keyDown(with: returnKey)
    files.remove(["one.txt"], on: .server); settle(); check(ask()!.question.words.contains("cannot be undone") && ask()!.question.title.contains(desk.name), "a server: for good, and which one"); ask()!.safe.performClick(nil); settle()
    check(FileManager.default.fileExists(atPath: mac.appendingPathComponent("one.txt").path), "nothing was removed")
    // Names in the list itself.
    func inPlace() -> TermInPlace? { all(w.contentView!, TermInPlace.self).first }
    func retype(_ s: String) { inPlace()!.input.stringValue = s; inPlace()!.input.currentEditor()?.string = s }
    let col = files.left!
    col.name("one.txt"); settle(); still("a new name for a file")
    check(inPlace()?.input.stringValue == "one.txt" && inPlace()?.input.currentEditor()?.selectedRange == NSRange(location: 0, length: 3), "typed in the list, all but the ending is picked")
    retype("a/b"); inPlace()!.go(); check(inPlace()?.wrong == true && !bubbles().isEmpty, "what is wrong is said under it, and it stays")
    retype("two.txt"); inPlace()!.go(); wait { inPlace()?.wrong == true && !desk[.mac].busy }; check(inPlace() != nil && FileManager.default.fileExists(atPath: mac.appendingPathComponent("one.txt").path), "a name that is there already: said, and nothing is lost")
    retype("three.txt"); inPlace()!.go(); wait { inPlace() == nil && !desk[.mac].busy }; check(FileManager.default.fileExists(atPath: mac.appendingPathComponent("three.txt").path), "then it has its name")
    col.name(nil); settle(); retype("New one"); inPlace()!.go(); wait { inPlace() == nil && !desk[.mac].busy }; var isFolder: ObjCBool = false
    check(FileManager.default.fileExists(atPath: mac.appendingPathComponent("New one").path, isDirectory: &isFolder) && isFolder.boolValue, "a new folder")
    col.goTo(); settle(); check(inPlace()?.input.stringValue == desk[.mac].path, "the path itself is typed in"); retype(home.path); inPlace()!.go(); wait { !desk[.mac].busy && !desk[.mac].path.hasSuffix("files") }; check(inPlace() == nil && desk[.mac].path.hasSuffix(home.lastPathComponent), "and it goes there")
    col.name(nil); _ = inPlace()!.control(inPlace()!.input, textView: NSTextView(), doCommandBy: #selector(NSResponder.cancelOperation(_:))); check(inPlace() == nil, "Esc leaves it")
    w.run(.close); settle(); if let a = ask() { a.buttons[0].performClick(nil) }; settle()

    // The name of a tab, in the tab.
    w.pick(0); settle(); let tab0 = w.tabs[0], called = tab0.name
    w.strip.onName(0); settle(); still("a tab's name"); check(inPlace() != nil && keyboard() === inPlace()!.input && inPlace()!.frame.width >= 150, "typed in the tab")
    retype("Mine"); inPlace()!.go(); settle(); check(inPlace() == nil && tab0.name == "Mine" && w.firstResponder is TermView, "Return: its name, and the keyboard in the terminal")
    w.strip.onName(0); retype(String(repeating: "x", count: 61)); inPlace()!.go(); check(inPlace()?.wrong == true && tab0.name == "Mine", "too long: said, and it stays"); inPlace()!.end()
    w.strip.onName(0); retype("Other"); w.focusScreen(); wait { inPlace() == nil }; check(inPlace() == nil && tab0.name == "Other" && w.firstResponder is TermView, "a click elsewhere keeps it")
    w.strip.onName(0); retype(""); inPlace()!.go(); check(tab0.name.isEmpty, "left empty: called after its server"); tab0.name = called; w.focusScreen()
    // The name of a group of commands, in its heading.
    open(true); panel().turn(to: .commands); settle(); panel().deck.onRename("Machine"); settle(); still("a group's name"); check(inPlace() != nil && keyboard() === inPlace()!.input, "typed in the heading")
    let other = st.folders.first { $0 != "Machine" }; if let other { retype(other); inPlace()!.go(); check(inPlace()?.wrong == true, "a name that is taken") }
    retype("Box"); inPlace()!.go(); settle(); check(st.folders.contains("Box") && !st.folders.contains("Machine") && st.commands.contains { $0.group == "Box" }, "its new name, with its commands")

    // The keys: a page of the panel.
    open(false); w.focusScreen(); w.run(.keys); settle(); still("the keys"); check(w.root.shown && panel().guest is TermKeysPage, "a page of the panel"); look("the keys")
    w.run(.keys); settle(); check(panel().guest == nil && !w.root.shown && w.firstResponder is TermView, "once more: away, and the keyboard is back")
    // Saving in one press and Return.
    w.recall.add("df -h /srv", place: w.current!.kind.id, name: "", at: Date()); w.run(.save); settle()
    check(panel().isForm && field(panel().form!, "Command").stringValue == "df -h /srv" && keyboard() === field(panel().form!, "Name"), "Cmd-S: the last one that was run, the cursor at its name: \(field(panel().form!, "Command").stringValue)")
    let kepts = st.commands.count; panel().form!.go(); settle(); check(st.commands.count == kepts + 1 && w.firstResponder is TermView && !w.root.shown, "Return: saved, and back in the terminal")
    // The log.
    w.run(.log); settle(); still("the log"); let lf = panel().form as! TermLogForm; field(lf, "Container").stringValue = "api"; lf.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field(lf, "Container")))
    check(lf.save.title == "Run" && !lf.save.dimmed, "ready to run"); look("the log"); seen = [:]; for x in w.space!.panes { seen[ObjectIdentifier(x)] = text(x) }; let front = w.current!; lf.go(); settle()
    wait { text(front).count > seen[ObjectIdentifier(front)]!.count }; check(text(front).contains("docker") && panel().form == nil && w.firstResponder is TermView, "it is typed in the screen in front")
    // The folded fields of a server.
    w.newPage(); settle(); w.start.onServer(nil); let sf = panel().form as! TermServerForm
    check(!sf.isWhole && field(sf, "Port").isHiddenOrHasHiddenAncestor && !field(sf, "Address").isHiddenOrHasHiddenAncestor, "the rare ones are folded")
    put(sf, "Address", "203.0.113.7"); put(sf, "Port", "99999999"); sf.go(); settle(); check(sf.isWhole && !field(sf, "Port").isHiddenOrHasHiddenAncestor && box(sf, "Port").wrong, "one that is wrong opens them"); panel().takeForm(); w.root.leave(); settle()

    // Fewer lines kept: asked in the settings, under what was picked.
    let set = panel().settings; var cut = 0
    if panel().page != .settings || !w.root.shown { w.run(.settings) }; settle()
    set.ask("Some go for good.", for: .saved()) { cut += 1 }; settle(); check(set.isAsking && (keyboard() as? FormButton)?.title == "Keep them", "asked there, the safe answer has the keyboard")
    (keyboard() as! FormButton).keyDown(with: returnKey); check(!set.isAsking && cut == 0, "Return keeps them"); set.ask("Some go for good.", for: .saved()) { cut += 1 }; set.answer(true); check(cut == 1 && !set.isAsking, "only the other one drops them"); still("the settings")

    // Cmd-Q shuts the window and no more, whatever is on the panel; the app's own menu never hears of it.
    final class Ear: NSObject { var heard = 0; @objc func quit() { heard += 1 } }
    let ear = Ear(), bar = NSMenu(), top = NSMenuItem(), sub = NSMenu(), had0 = app.mainMenu
    sub.addItem(withTitle: "Close", action: #selector(Ear.quit), keyEquivalent: "q").target = ear; top.submenu = sub; bar.addItem(top); app.mainMenu = bar
    func quitKey() { let e = press("q", 12, .command); if !w.performKeyEquivalent(with: e) { _ = app.mainMenu!.performKeyEquivalent(with: e) }; settle() }
    open(true); let last = busy(), open0 = w.tabs.count
    w.start.onAddCommand(); put(panel().form!, "Command", "half"); quitKey()
    check(ear.heard == 0 && panel().form?.isAsking == true && w.tabs.count == open0 && last.busyWith != nil, "Cmd-Q with a draft: it is asked about, the window stays"); quitKey(); check(ear.heard == 0 && panel().form != nil && w.tabs.count == open0, "pressed again: still asked")
    panel().form!.stay.performClick(nil); panel().takeForm(); w.root.leave(); settle()
    w.focusScreen(); w.run(.close); settle(); check(ask() != nil, "a question"); quitKey()
    check(ear.heard == 0 && ask()?.title == "Close the window" && w.tabs.count == open0 && keyboard() === ask()!.safe, "Cmd-Q over a question: now it is the window's, one question, the safe answer first")
    ask()!.safe.performClick(nil); w.run(.keys); settle(); quitKey(); check(ear.heard == 0 && ask() != nil && w.tabs.count == open0, "over the keys too"); ask()!.safe.performClick(nil)
    w.strip.onName(0); quitKey(); check(ear.heard == 0 && ask() != nil && w.tabs.count == open0, "and while a name is typed"); ask()!.safe.performClick(nil); settle()
    last.close(); wait { last.busyWith == nil }; w.start.onAddCommand(); settle(); quitKey(); check(ear.heard == 0 && w.tabs.isEmpty, "nothing to lose, an empty form: the window shuts, the app does not hear of it")
    app.mainMenu = had0

    // While a server has not answered, its screen says so; the question it asks is never covered.
    TermWindow.ssh = CommandLine.arguments[1]
    let far = ["quick-fine", "quick-slow-reach", "quick-fail-refused"].map { TermSession.Kind.saved(TermServer(id: $0, name: $0, address: $0 + ".example")) }
    let c = TermWindow(); c.newPage(); c.open(far); c.contentView!.layoutSubtreeIfNeeded()
    let ps = c.stage.panes
    func labels(_ v: NSView) -> [String] { all(v, NSTextField.self).filter { !$0.isHidden && !$0.stringValue.isEmpty }.map(\.stringValue) }
    func buttons(_ v: NSView) -> [FormButton] { all(v, FormButton.self).filter { !$0.isHidden && !$0.frame.isEmpty } }
    check(ps.count == 3 && ps.allSatisfy { !$0.wait.isHidden } && c.strip.busyTabs == [true], "all three say so from the first moment")
    wait { ps[0].wait.isHidden && ps[1].session.connect?.step == .reach && ps[2].session.ended != nil }; c.contentView!.layoutSubtreeIfNeeded()
    check(ps[0].wait.isHidden && ps[0].session.connect == nil && !ps[1].wait.isHidden && !ps[2].wait.isHidden, "a slow one holds up nobody")
    check(labels(ps[1].wait).contains("Reaching the server") && Set(buttons(ps[1].wait).map(\.title)).isSubset(of: ["Show details", "Cancel"]) && buttons(ps[1].wait).contains { $0.title == "Cancel" }, "the step: \(labels(ps[1].wait))")
    ps[1].wait.clock = { ProcessInfo.processInfo.systemUptime + 9 }; c.refresh(); ps[1].layoutSubtreeIfNeeded(); ps[1].wait.layoutSubtreeIfNeeded()
    check(labels(ps[1].wait).contains { $0.contains("VPN") } && Set(buttons(ps[1].wait).map(\.title)).isSuperset(of: ["Cancel", "Try again"]), "slow: \(labels(ps[1].wait)) \(buttons(ps[1].wait).map(\.title))")
    check(labels(ps[2].wait).contains("The server refused this port.") && labels(ps[2].wait).contains { $0.hasPrefix("ssh: connect to host") } && Set(buttons(ps[2].wait).map(\.title)).isSuperset(of: ["Try again", "Edit server"]), "why not: \(labels(ps[2].wait))")
    check(c.strip.busyTabs == [true] && c.start.connecting == ["saved:quick-slow-reach"], "the tab and the card: \(c.start.connecting)")
    buttons(ps[1].wait).first { $0.title == "Cancel" }!.performClick(nil); wait { ps[1].session.ended != nil }; ps[1].wait.layoutSubtreeIfNeeded()
    check(labels(ps[1].wait).contains("Connecting was cancelled.") && c.strip.busyTabs == [false] && c.start.connecting.isEmpty, "cancelled")
    buttons(ps[1].wait).first { $0.title == "Try again" }!.performClick(nil); wait { ps[1].session.connect?.step == .reach }; check(ps[1].session.isConnecting && c.strip.busyTabs == [true], "and again")
    for n in [NSSize(width: 60, height: 40), NSSize(width: 150, height: 90), NSSize(width: 300, height: 250), NSSize(width: 2000, height: 1200)] {
        let v = TermWaitView(c.look); v.frame = NSRect(origin: .zero, size: n)
        for end in [nil, .stopped, .failed(.keyChanged)] as [TermConnect.End?] {
            v.clock = { 1000 }; v.show(far[0], TermConnect(began: 900, step: .sign, end: end, line: String(repeating: "word ", count: 80), log: ["a"]), many: false); v.needsLayout = true; v.layoutSubtreeIfNeeded()
            let seen = v.subviews.filter { !$0.isHidden && !$0.frame.isEmpty && !($0 is NSProgressIndicator) && !($0 is NSImageView) }
            check(seen.contains { $0 is NSTextField }, "something is said at \(n)")
            if n.width >= 150 { check(seen.allSatisfy { v.bounds.insetBy(dx: -4, dy: 0).contains($0.frame) }, "within \(n): \(seen.map(\.frame))") }
            for (i, a) in seen.enumerated() { for b in seen[(i + 1)...] where a.frame.insetBy(dx: 1, dy: 1).intersects(b.frame.insetBy(dx: 1, dy: 1)) { check(false, "nothing over another at \(n): \(a.frame) \(b.frame)") } }
        }
    }
    // A server that does not answer any more: its screen says so, and so do the tab, the list and the card. Nothing of its text is covered.
    do {
        let was = (TermPulse.every, TermPulse.calm, TermPulse.over, TermManners.name); TermPulse.every = 1; TermPulse.calm = 0.5; TermPulse.over = 1.6; TermManners.name = "devbuddy-sshrc-test-\(getpid())"
        defer { TermPulse.every = was.0; TermPulse.calm = was.1; TermPulse.over = was.2; try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + TermManners.name); TermManners.name = was.3 }
        let dead = TermWindow.ssh + ".dead"; defer { try? FileManager.default.removeItem(atPath: dead) }
        let l = TermWindow(); l.newPage(); l.open((1...3).map { .saved(TermServer(id: "live\($0)", name: "web-\($0)", address: "quick-live-\($0).example")) }); l.contentView!.layoutSubtreeIfNeeded()
        var ls = l.stage.panes; let t = l.space!, at = l.tabs.firstIndex { $0 === t }!
        func bar(_ p: TermPane) -> TermEndBar { all(p, TermEndBar.self)[0] }
        func lay() { l.refresh(); l.contentView!.layoutSubtreeIfNeeded(); ls.forEach { $0.layoutSubtreeIfNeeded() } }
        func icons() -> [TermStand] { [TermStand(t.panes)] }
        wait { ls.allSatisfy { $0.session.connect == nil && text($0.session).contains("demo$") } }; lay()
        check(ls.allSatisfy { bar($0).isHidden } && l.strip.busyTabs == [false] && icons() == [.up], "all is well: nothing is said")
        // Full of text down to the last line.
        ls[1].session.send("seq 1 300\r"); wait { text(ls[1].session).contains("300demo$") }; lay()
        let size = ls[1].session.with { ($0.cols, $0.rows) }
        t.together = true
        ls[1].session.send("die\r"); wait { ls[1].session.isWaiting }; lay()
        check(ls[1].session.isWaiting && !bar(ls[1]).isHidden && labels(bar(ls[1]))[0].hasPrefix("The server does not answer yet, waiting… ") && buttons(bar(ls[1])).isEmpty, "waiting: \(labels(bar(ls[1])))")
        check(all(bar(ls[1]), TermSpin.self)[0].turns && l.strip.busyTabs == [true] && icons() == [.waiting] && l.start.silent == ["saved:live2"], "something turns, on the tab too")
        func clear(_ what: String, line: Int = #line) {   // the last line of text stands above the bar
            let p = ls[1], low = p.term.frame.minY + p.term.foot
            check(low <= bar(p).frame.minY + 1, "\(what): nothing is covered, \(low) \(bar(p).frame)", line: line)
            check(p.session.with { ($0.cols, $0.rows) } == size, "\(what): the server is told of no other size", line: line)
        }
        clear("waiting")
        l.term!.insertText("x", replacementRange: none); check(ls[1].session.isHolding || l.space!.current !== ls[1].session, "typed in all: held for it"); lay()
        check(labels(bar(ls[1])).contains("What you type is sent when the server answers."), "and that is said: \(labels(bar(ls[1])))")
        wait { ls[1].session.isLost }; lay()
        check(labels(bar(ls[1])).contains("Lost the connection to web-2") && labels(bar(ls[1])).contains("What you typed just now was not sent.") && buttons(bar(ls[1])).contains { $0.title == "Connect again" }, "lost: \(labels(bar(ls[1])))")
        check(!buttons(bar(ls[1])).contains { $0.title.contains("all") } && icons() == [.lost] && l.start.lost == ["saved:live2"] && (ls[1].accessibilityLabel() ?? "").contains("gets what") == false && t.reach == 2 && t.together, "the tab, the card, and out of typing in all")
        clear("lost")
        let beside = all(l.contentView!, TermRowButton.self).filter { !$0.isHiddenOrHasHiddenAncestor && $0.title.hasPrefix("web-") }
        check(beside.map(\.title) == ["web-1", "web-2", "web-3"] && beside[1].warns && !beside[0].warns && beside[1].accessibilityLabel() == "web-2 (connection lost)", "the list beside: a sign, and the whole name: \(beside.map(\.title))")
        ls[1].session.anchor = ls[1].session.with { $0.firstRow }; ls[1].needsLayout = true; lay(); check(ls[1].term.frame.maxY <= bar(ls[1]).frame.minY + 1, "scrolled back: to the last line too"); ls[1].session.anchor = nil
        // All of them, and one press for all.
        FileManager.default.createFile(atPath: dead, contents: nil); wait { ls.allSatisfy(\.session.isLost) }; lay()
        check(ls.allSatisfy { p in all(bar(p), FormButton.self).contains { $0.title == "Connect all 3 again" } }, "all three: one button for them")
        for p in ls { let seen = buttons(bar(p)).map(\.frame) + all(bar(p), NSTextField.self).filter { !$0.isHidden && !$0.stringValue.isEmpty }.map(\.frame)
            for (i, a) in seen.enumerated() { check(bar(p).bounds.insetBy(dx: -1, dy: -1).contains(a), "inside: \(a) \(bar(p).bounds)"); for b in seen[(i + 1)...] { check(!a.insetBy(dx: 1, dy: 1).intersects(b.insetBy(dx: 1, dy: 1)), "nothing over another: \(a) \(b)") } } }
        l.pick(at); l.newPage(); l.refresh(); l.contentView!.layoutSubtreeIfNeeded(); check(l.start.lost.count == 3, "seen from the Station"); l.pick(at); ls = l.stage.panes; lay()
        try? FileManager.default.removeItem(atPath: dead)
        bar(ls[0]).onAll(); check(ls.allSatisfy(\.session.isConnecting) && !t.together, "all begin again, and typing in all is off"); wait { ls.allSatisfy { $0.session.connect == nil } }; lay()
        check(ls.allSatisfy { bar($0).isHidden && $0.session.link == nil } && icons() == [.up] && l.start.lost.isEmpty, "and all is well: \(ls.map { ("\($0.session.link as Any)", $0.session.ended, bar($0).isHidden) }) \(l.start.lost) \(icons()) \(text(ls[0].session).suffix(200))")
        check(text(ls[1].session).contains("299300"), "the text before it is still there")
        // One comes back by itself: it is not typed into with the others until the person says so.
        t.together = true; ls[2].session.send("die 5\r"); wait { ls[2].session.isLost }; check(t.together && t.reach == 2, "past it"); wait { ls[2].session.link == nil }; check(!t.together && ls[2].session.ended == nil, "there again: typing in all is off")
        // Hung up from there: the same words; signed out: others.
        ls[2].session.send("drop\r"); wait { ls[2].session.ended != nil }; lay(); check(labels(bar(ls[2])).contains("Lost the connection to web-3") && icons() == [.lost], "hung up: \(labels(bar(ls[2])))")
        ls[0].session.send("sh -c 'exit 4'\r"); ls[0].session.send("exit\r"); wait { ls[0].session.ended != nil }; lay(); check(labels(bar(ls[0])).contains("Signed out of web-1"), "signed out: \(labels(bar(ls[0])))")
        // At any width the words are there.
        for n in [120, 200, 260, 340, 520, 1000] as [CGFloat] {
            let b = bar(ls[2]), h = b.height(in: n); b.frame = NSRect(x: 0, y: 0, width: n, height: h); b.needsLayout = true; b.layoutSubtreeIfNeeded()
            check(all(b, NSTextField.self).first { $0.stringValue.hasPrefix("Lost") }.map { !$0.isHidden && $0.frame.maxY <= h && $0.frame.width >= 40 } == true && buttons(b).contains { $0.title == "Connect again" && $0.frame.maxY <= h }, "at \(n): \(h)")
        }
        l.sessions.forEach { $0.close() }; l.close()
    }
    let quiz = TermSession.Kind.saved(TermServer(id: "q", name: "q", address: "quick-ask-password.example")); c.newTab(quiz)
    let q = c.stage.panes[0]; wait { q.session.connect?.spoke == true }
    check(q.wait.isHidden && q.session.isConnecting && c.strip.busyTabs == [true, true] && text(q.session).contains("password:"), "a question is not covered, and the tab still turns")
    q.session.send("x\r"); q.session.send("x\r"); q.session.send("x\r"); wait { q.session.ended != nil }
    check(q.wait.isHidden && labels(q).contains("The server did not take the key or the password.") , "why, below what was said: \(labels(q))")
    c.tabs.flatMap(\.panes).forEach { $0.close() }

    // The password of a server. In its form:
    do {
        var did: [TermPassChange] = []
        let shop = TermServer(id: "pw", name: "Shop", address: "quick-ask-password.example", user: "deploy")
        func form(holds: Bool, refused: Bool = false) -> TermServerForm { let f = TermServerForm(paper, shop, new: false, others: [], holds: holds, refused: refused) { _ in nil }; f.onPass = { did.append($1); return nil }; _ = hold(f); f.layoutSubtreeIfNeeded(); return f }
        func said(_ f: NSView) -> String { labels(f).joined(separator: "|") }
        func link(_ f: NSView, _ t: String) -> FormButton? { all(f, FormButton.self).first { $0.title == t && !$0.isHiddenOrHasHiddenAncestor } }
        var f = form(holds: false)
        check(box(f, "Password").isHiddenText && link(f, "Use a key") != nil && f.change == .none && said(f).contains("Keychain"), "empty: hidden, may stay so: \(said(f))")
        put(f, "Password", "s3cret one"); check(f.change == .set("s3cret one") && box(f, "Password").eye?.isHidden == false, "typed")
        box(f, "Password").eye!.performClick(nil); check(!box(f, "Password").isHiddenText && field(f, "Password").stringValue == "s3cret one", "shown when asked for, and still there"); check(box(f, "Password").input.isActive, "with the keyboard in it")
        box(f, "Password").eye!.performClick(nil); check(box(f, "Password").isHiddenText && field(f, "Password").stringValue == "s3cret one", "and hidden again")
        f.go(); check(did == [.set("s3cret one")], "saved: \(did)")
        f = form(holds: false); put(f, "Password", "a\u{7}b"); check(f.save.dimmed && box(f, "Password").wrong, "one that no terminal takes"); f.go(); check(did.count == 1, "is not saved")
        f = form(holds: true); check(f.change == .none && field(f, "Password").stringValue.isEmpty && link(f, "Forget") != nil, "one is kept: it is not shown, nor in the field")
        link(f, "Forget")!.performClick(nil); check(f.change == .forget && link(f, "Keep") != nil, "forget"); link(f, "Keep")!.performClick(nil); check(f.change == .none, "or not")
        put(f, "Address", "other.example"); check(f.change == .forget && said(f).contains("forgets the old password"), "another place: the old one goes, and it says so: \(said(f))")
        put(f, "Address", shop.address); check(f.change == .none, "back again: it stays"); put(f, "User", "root"); check(f.change == .forget, "another user too")
        f = form(holds: true, refused: true); check(box(f, "Password").wrong && said(f).contains("did not take it"), "the server did not take it")

        // Offered once it has worked, beside the terminal.
        try! store.put(shop); let c = TermWindow(); c.newPage(); c.contentView!.layoutSubtreeIfNeeded()
        let kind = TermSession.Kind.saved(shop), id = kind.id
        func side() -> TermAsk? { all(c.contentView!, TermAsk.self).first }
        func enter() -> TermSession { c.newTab(kind); let s = c.current!; wait { s.connect?.spoke == true }; s.send("demo\r"); wait { s.connect == nil }; return s }
        var s = enter(); wait { side() != nil }
        check(side()?.question.title == "Remember the password of “Shop”?" && side()?.question.words.contains("demo") == false && !TermSafe.has(id), "offered, not yet kept: \(side()?.question.title ?? "nothing")")
        check(!(c.firstResponder is FormButton), "the keyboard stays where it was: \(String(describing: c.firstResponder))")
        side()?.buttons.last?.performClick(nil); settle(); check(side() == nil && !TermSafe.has(id), "No"); s.close(); s = enter(); RunLoop.main.run(until: Date().addingTimeInterval(1)); check(side() == nil, "is not asked again"); s.close()
        UserDefaults.standard.removeObject(forKey: "terminalPasswordNo"); s = enter(); wait { side() != nil }; side()?.buttons.first?.performClick(nil); settle()
        check(TermSafe.has(id) && side() == nil, "Remember"); s.close()
        c.newTab(kind); s = c.current!; wait { s.connect == nil }; check(s.connect == nil && s.ended == nil, "and next time it is filled in"); RunLoop.main.run(until: Date().addingTimeInterval(0.7)); check(side() == nil, "with nothing to ask"); s.close()
        // Lost, and connected again with one press for both: the kept password is filled in, and nothing runs by itself.
        do {
            let was = (TermPulse.every, TermPulse.calm, TermPulse.over, TermManners.name); TermPulse.every = 1; TermPulse.calm = 0.5; TermPulse.over = 1.6; TermManners.name = "devbuddy-sshrc-pass-\(getpid())"
            defer { TermPulse.every = was.0; TermPulse.calm = was.1; TermPulse.over = was.2; try? FileManager.default.removeItem(atPath: NSTemporaryDirectory() + TermManners.name); TermManners.name = was.3 }
            let far = ["lp1", "lp2"].map { TermServer(id: $0, name: $0, address: "quick-live-pass-\($0).example", user: "demo") }
            for v in far { try! store.put(v); let k = TermSession.Kind.saved(v); check(TermSafe.keep(k.id, Array("demo".utf8), place: TermPassKey(k)!.place), "kept for \(v.name)") }
            let c = TermWindow(); c.newPage(); c.open(far.map { .saved($0) }); c.contentView!.layoutSubtreeIfNeeded(); let ps = c.stage.panes, both = ps.map(\.session)
            wait { both.allSatisfy { $0.connect == nil && text($0).contains("demo$") } }; check(both.count == 2 && both.allSatisfy { $0.connect == nil && $0.ended == nil }, "both are in")
            both.forEach { $0.send("die\r") }; wait { both.allSatisfy(\.isLost) }; both[0].send("echo sur\"\"prise\r"); c.refresh(); c.contentView!.layoutSubtreeIfNeeded(); ps.forEach { $0.layoutSubtreeIfNeeded() }
            let one = all(ps[0], FormButton.self).first { $0.title == "Connect all 2 again" }; check(one != nil, "one button for both"); one?.performClick(nil)
            wait { both.allSatisfy { $0.link == nil && $0.connect == nil && $0.ended == nil } }; RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            check(both.allSatisfy { $0.link == nil && $0.connect == nil && $0.ended == nil } && all(c.contentView!, TermAsk.self).isEmpty, "both are in again, and nobody was asked: \(both.map { String(describing: $0.connect?.step) })")
            check(!text(both[0]).contains("surprise"), "what was typed while it was lost did not run")
            both[0].send("echo he\"\"re\r"); wait { text(both[0]).contains("rehere") }; check(text(both[0]).contains("rehere"), "and it works"); both.forEach { $0.close() }
        }
        // One that the server does not take any more.
        _ = TermSafe.keep(id, Array("old one".utf8), place: TermPassKey(kind)!.place)
        c.newTab(kind); s = c.current!; wait { s.connect?.spoke == true && TermSafe.isRefused(id) }; wait { c.root.notice.says.contains("did not take") }
        check(c.root.notice.says.contains("did not take the saved password"), "said: \(c.root.notice.says)"); s.send("demo\r"); wait { side() != nil }
        check(side()?.question.title == "Replace the saved password of “Shop”?", "the one that worked is offered in its place"); side()?.buttons.first?.performClick(nil); settle(); check(!TermSafe.isRefused(id), "replaced"); s.close()
        // A key that the server does not take.
        let file = home.appendingPathComponent("id_made_up"); try! Data("made up".utf8).write(to: file)
        var keyed = TermServer(id: "ky", name: "Keyed", address: "quick-key-refused.example", user: "deploy"); keyed.key = file.path; try! store.put(keyed)
        c.newTab(.saved(keyed)); s = c.current!; wait { c.root.notice.says.contains("id_made_up") }
        check(c.root.notice.says == "“Keyed” did not take id_made_up for the user deploy, so it asks for a password." && all(c.root.notice, FormButton.self).contains { $0.title == "Edit the server" && !$0.isHidden }, "why a password is asked for although a key was chosen: \(c.root.notice.says)"); s.close()
        // The password of a key file: in the form only for a file that has one, and never mixed up with the server's.
        do {
            let locked = home.appendingPathComponent("id_locked").path, plain = home.appendingPathComponent("id_plain").path
            func gen(_ p: String, _ word: String) { let g = Process(); g.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen"); g.arguments = ["-q", "-t", "ed25519", "-N", word, "-C", "made for a test", "-f", p]; g.standardOutput = FileHandle.nullDevice; try! g.run(); g.waitUntilExit() }
            gen(locked, "key demo"); gen(plain, "")
            let its = "Password of the key file"
            var one = TermServer(id: "k1", name: "One", address: "quick-phrase-1.example", user: "deploy"), two = TermServer(id: "k2", name: "Two", address: "quick-phrase-2.example", user: "deploy"); one.key = locked; two.key = locked
            var did: [TermPassChange] = [], server: [TermPassChange] = [], now = (holds: false, refused: false)
            func form(_ key: String) -> TermServerForm { var s = one; s.key = key; let f = TermServerForm(paper, s, new: false, others: []) { _ in nil }; f.ofKey = { _ in now }; f.onPhrase = { did.append($1); return nil }; f.onPass = { server.append($1); return nil }; _ = hold(f); f.draw(); f.layoutSubtreeIfNeeded(); return f }
            var f = form(plain); check(box(f, its).isHiddenOrHasHiddenAncestor && !f.isWhole && f.keyChange == .none, "a key without one: no field for it"); check(box(form(""), its).isHiddenOrHasHiddenAncestor, "nor without a key")
            f = form(locked); check(!box(f, its).isHiddenOrHasHiddenAncestor && box(f, its).isHiddenText && said(f).contains("Kept in this Mac's Keychain"), "a key with one: \(said(f))")
            func wrongs() -> Bool { box(f, its).wrong && said(f).contains("does not open the key") }
            put(f, its, "k3y word"); f.go(); check(said(f).contains("Trying it on the key"), "it is tried first: \(said(f))"); wait { wrongs() }; check(wrongs() && did.isEmpty && f.save.dimmed, "a wrong one is told here, and not saved: \(said(f)) \(did)")
            put(f, its, "key dem"); check(!box(f, its).wrong, "typing on: nothing is wrong yet"); TermServerForm.pause = 0.05; put(f, its, "k3y"); RunLoop.main.run(until: Date().addingTimeInterval(1)); check(!box(f, its).wrong, "nor in a pause")
            put(f, its, "key demo"); wait { said(f).contains("Right.") }; check(said(f).contains("Right."), "but a right one is"); f.go(); check(did == [.set("key demo")] && server == [.none], "saved as the key's, not as the server's: \(did) \(server)")
            f = form(locked); put(f, its, "key demo"); f.go(); wait { did.count == 2 }; check(did.count == 2, "Save at once: it waits for the answer and goes on"); did = []
            // Brought in: pasted, dropped, chosen. The clipboard here is one of the test's own.
            let board = NSPasteboard(name: .init("local.term.tests.\(getpid())")); TermServerForm.board = board; defer { board.releaseGlobally() }
            func copy(_ s: String) { board.clearContents(); board.setString(s, forType: .string) }
            func words(in p: String) -> String { try! String(contentsOfFile: p, encoding: .utf8) }
            let passing = TermKeyText.isPassing; TermKeyText.isPassing = { $0.contains("/stick/") }; defer { TermKeyText.isPassing = passing }
            f = form(""); f.bring(plain + ".pub"); check(said(f).contains("public half") && link(f, "Use the private one") != nil, "the public half: \(said(f))"); link(f, "Use the private one")!.performClick(nil); check(f.stamp.contains(plain) && !said(f).contains("public half"), "the private one beside it: \(f.stamp)")
            f.bring(locked); check(f.stamp.contains(locked) && !box(f, its).isHidden && box(f, its).input.isActive, "dropped: used where it is, and its password is next"); check(TermKeyText.read(locked) != nil && c.store.vault.files.isEmpty, "no copy")
            chmod(locked, 0o644); f = form(locked); check(said(f).contains("Others can read this file"), "too open: \(said(f))"); var s0 = stat(); stat(locked, &s0); check(s0.st_mode & 0o777 == 0o644, "not changed by itself"); link(f, "Only me")!.performClick(nil); stat(locked, &s0); check(s0.st_mode & 0o777 == 0o600 && !said(f).contains("Others can"), "one press")
            f = form(""); copy("PuTTY-User-Key-File-3: ssh-ed25519\n"); f.pasteKey(); check(said(f).contains("PuTTYgen"), "PuTTY: \(said(f))"); copy("hello"); f.pasteKey(); check(said(f).contains("no private key on the clipboard"), "no key"); copy(String(words(in: locked).prefix(120))); f.pasteKey(); check(said(f).contains("Only a part"), "a part: \(said(f))")
            copy("-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n-----END OPENSSH PRIVATE KEY-----"); f.pasteKey(); wait { said(f).contains("cannot read this key") }; check(said(f).contains("cannot read this key"), "damaged: \(said(f))")
            // From the paste to the shell, in the window: nothing is asked on the way.
            func form() -> TermServerForm? { all(c.contentView!, TermServerForm.self).first }
            func fresh(_ name: String, _ host: String) -> TermServerForm { c.newPage(); c.start.onServerWith(""); settle(); let f = form()!; put(f, "Address", host); put(f, "User", "deploy"); put(f, "Name", name); return f }
            copy("Here is the key:\r\n" + words(in: locked).replacingOccurrences(of: "\n", with: "\r\n")); f = fresh("Pasted", "quick-phrase-new-1.example"); f.pasteKey(); settle()
            check(box(f, its).input.isActive && said(f).contains("Pasted key") == false, "pasted: its password is next"); check(link(f, "Clear clipboard") != nil, "the clipboard still has it"); link(f, "Clear clipboard")!.performClick(nil); check(board.string(forType: .string) == nil && link(f, "Clear clipboard") == nil, "until it is cleared")
            check(c.store.vault.files.isEmpty, "nothing is written before Save"); put(f, its, "key demo"); f.go(); wait { form() == nil }; settle()
            let mine = c.store.vault.files; let made = c.store.servers.first { $0.name == "Pasted" }
            check(mine.count == 1 && made?.key == mine[0] && TermSafe.has(TermPassKey.id(file: mine[0])), "kept by the app, with its password: \(mine) \(made?.key ?? "")")
            c.newTab(.saved(made!)); let first = c.current!; wait { first.connect == nil }; check(first.connect == nil && first.ended == nil && side() == nil, "the first connection asks nothing"); first.close()
            // One without a password gets one here.
            let open = words(in: plain), secret = String(open.split(separator: "\n")[2]); copy(open); f = fresh("Bare", "quick-phrase-new-2.example"); f.pasteKey(); settle(); let new = "New password for the key"
            check(!box(f, new).isHidden && said(f).contains("whoever copies the file"), "said, and offered: \(said(f))"); put(f, new, "br4nd new"); f.go(); wait { form() == nil }; settle()
            let bare = c.store.servers.first { $0.name == "Bare" }!, at = (bare.key as NSString).expandingTildeInPath
            check(TermKeyFile(at)?.isLocked == true && TermKeyCheck.check(TermKeyText.read(at)!, Array("br4nd new".utf8)) == .fits && TermSafe.has(TermPassKey.id(file: at)), "locked before it is written")
            for u in FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)!.compactMap({ $0 as? URL }) where u.lastPathComponent != "id_plain" { if let d = try? Data(contentsOf: u) { check(d.range(of: Data(secret.utf8)) == nil && d.range(of: Data("br4nd new".utf8)) == nil, "the open key is not in \(u.lastPathComponent)") } }
            check(!"\(UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:])\(UserDefaults.standard.dictionaryRepresentation())".contains("br4nd new"), "nor in the settings")
            // Removed: the server first, and the key only by itself.
            c.start.onRemoveServer(bare); settle(); check(FileManager.default.fileExists(atPath: at) && TermSafe.has(TermPassKey.id(file: at)) && c.root.notice.says.contains("page of keys"), "the key stays: \(c.root.notice.says)")
            c.start.onRemoveKey(mine[0]); settle(); check(c.store.vault.files.contains(mine[0]), "one in use is not removed"); c.start.onRemoveKey(plain); settle(); check(FileManager.default.fileExists(atPath: plain), "nor a file of the person's")
            c.start.onRemoveKey(bare.key); settle(); check(!FileManager.default.fileExists(atPath: at) && !TermSafe.has(TermPassKey.id(file: at)), "removed with its password: \(c.root.notice.says)"); c.root.notice.undo(); settle(); check(FileManager.default.fileExists(atPath: at) && TermSafe.has(TermPassKey.id(file: at)), "and both are back")
            did = []; server = []
            f = form(locked); put(f, its, "a\u{7}b"); check(f.save.dimmed && box(f, its).wrong, "one that no terminal takes")
            now = (true, false); f = form(locked); check(f.keyChange == .none && field(f, its).stringValue.isEmpty && link(f, "Forget") != nil, "one is kept: not shown"); link(f, "Forget")!.performClick(nil); check(f.keyChange == .forget && link(f, "Keep") != nil && f.change == .none, "forget it alone")
            now = (true, true); f = form(locked); check(box(f, its).wrong && said(f).contains("did not open"), "it was wrong")

            try! c.store.put(one); try! c.store.put(two); let id = TermPassKey.id(file: locked)
            func start(_ v: TermServer) -> TermSession { c.newTab(.saved(v)); let s = c.current!; wait { s.connect?.spoke == true || s.connect == nil }; return s }
            var s = start(one); s.send("key demo\r"); wait { s.connect == nil }; wait { side() != nil }
            check(side()?.question.title == "Remember the password of the key file “id_locked”?" && !(c.firstResponder is FormButton) && !TermSafe.has(id), "offered: \(side()?.question.title ?? "nothing")")
            side()?.buttons.last?.performClick(nil); settle(); s.close(); s = start(two); s.send("key demo\r"); wait { s.connect == nil }; RunLoop.main.run(until: Date().addingTimeInterval(1)); check(side() == nil && !TermSafe.has(id), "No is no, for every server with this key"); s.close()
            UserDefaults.standard.removeObject(forKey: "terminalPasswordNo")
            // Two that ask at once: answered in one, kept, and the other one is in.
            s = start(one); let other = start(two); check(other.isConnecting && s.isConnecting, "both ask"); s.send("key demo\r"); wait { s.connect == nil && side() != nil }
            if side() == nil { c.pick(c.tabs.firstIndex { $0.panes.contains { $0 === s } }!); wait { side() != nil } }
            side()?.buttons.first?.performClick(nil); wait { other.connect == nil }; check(TermSafe.has(id) && other.connect == nil && other.ended == nil, "kept once, both are in"); RunLoop.main.run(until: Date().addingTimeInterval(0.7)); check(side() == nil, "with nothing more to ask"); s.close(); other.close()
            s = start(two); check(s.connect == nil && s.ended == nil && !text(s).contains("Enterpassphrasex"), "and next time it is filled in"); s.close()
            // Forgotten from the list of keys, and with the last server that uses it.
            c.newPage(); settle(); c.start.onForgetKey(locked); settle(); check(!TermSafe.has(id) && c.root.notice.says.contains("id_locked"), "forgotten: \(c.root.notice.says)"); c.root.notice.undo(); settle(); check(TermSafe.has(id), "and back")
            c.start.onRemoveServer(one); settle(); check(TermSafe.has(id) && c.root.notice.says.contains("Removed “One”") && !c.root.notice.says.contains("password"), "another server still uses the key: \(c.root.notice.says)")
            c.start.onRemoveServer(two); settle(); check(!TermSafe.has(id) && c.root.notice.says.contains("the password of its key"), "the last one: it goes too: \(c.root.notice.says)"); c.root.notice.undo(); settle(); check(TermSafe.has(id), "and comes back")
        }
        // Removed with its server, and back with it.
        c.newPage(); settle(); c.start.onRemoveServer(shop); settle(); check(!TermSafe.has(id) && c.root.notice.says.contains("and its password"), "both are gone: \(c.root.notice.says)")
        c.root.notice.undo(); settle(); check(TermSafe.has(id) && store.servers.contains { $0.id == shop.id }, "both are back")
        for f in FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)! { if let u = f as? URL, let d = try? Data(contentsOf: u) { for word in ["s3cret one", "old one", "k3y word", "key demo", "br4nd new"] { check(d.range(of: Data(word.utf8)) == nil, "\(word) is not in \(u.lastPathComponent)") } } }
        c.tabs.flatMap(\.panes).forEach { $0.close() }
    }
    SecKeychainDelete(chain)

    w.tabs.flatMap(\.panes).forEach { $0.close() }
    TermWindow.hangUp()
    print(failed == 0 ? "\(ran) terminal window checks passed" : "\(failed) of \(ran) FAILED")
    try? FileManager.default.removeItem(at: home)
    exit(failed == 0 ? 0 : 1)
}
MainActor.assumeIsolated { begin() }
